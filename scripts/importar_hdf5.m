function [data, internal_path] = open_hdf5(filename)
% Load HDF5 biomedical files automatically without specifying a dataset path.
% Supports flat datasets, nested groups (e.g., Octave-style HeartCycle .h5),
% and compound structs, returning a 1D or 2D plottable double array.

% Open file picker if no filename is provided
if nargin < 1 || isempty(filename)
    [file, path] = uigetfile({'*.h5;*.hdf5', 'HDF5 files (*.h5, *.hdf5)'}, ...
        'Select HDF5 biomedical file');
    if isequal(file, 0)
        error('Operation canceled: No file selected.');
    end
    filename = fullfile(path, file);
end

% Collect all datasets recursively from the HDF5 hierarchy
info = h5info(filename);
all_ds = collect_datasets(info, struct('path', {}, 'num_elems', {}, 'effective_dims', {}, 'class', {}));

% Keep only non-empty 1D/2D numeric datasets or compound datasets
is_valid = arrayfun(@(x) ...
    ((any(strcmp(x.class, {'H5T_FLOAT', 'H5T_INTEGER'})) && x.effective_dims <= 2) || ...
     strcmp(x.class, 'H5T_COMPOUND')) && x.num_elems > 0, all_ds);
candidates = all_ds(is_valid);

if isempty(candidates)
    error('No 1D or 2D numeric or compound datasets were found in this HDF5 file.');
end

% Exclude common time and metadata paths when other candidates exist
lower_paths = lower({candidates.path});
skip_suffixes = {'/time', '/time/value', '/abstime', '/abstime/value', ...
                 '/dims', '/dims/value', '/type', '/type/value', ...
                 '/label', '/label/value', '/unit', '/unit/value', ...
                 '/rate', '/rate/value', '/pfad', '/pfad/value'};
is_skip = endsWith(lower_paths, skip_suffixes);
if any(~is_skip)
    candidates = candidates(~is_skip);
end

% Sort candidates from largest to smallest (keeps file order on ties)
[~, order] = sort([candidates.num_elems], 'descend');
candidates = candidates(order);

% Select the first non-constant 1D/2D numeric dataset
data = [];
internal_path = '';
fallback_data = [];
fallback_path = '';

for k = 1:numel(candidates)
    raw_data = h5read(filename, candidates(k).path);
    signal = extract_numeric(raw_data);

    if isempty(signal)
        continue;
    end

    if isempty(fallback_data)
        fallback_data = signal;
        fallback_path = candidates(k).path;
    end

    vals = signal(:);
    finite_vals = vals(isfinite(vals));
    if ~isempty(finite_vals) && min(finite_vals) ~= max(finite_vals)
        data = signal;
        internal_path = candidates(k).path;
        break;
    end
end

% Fall back to the largest 1D/2D numeric dataset if all candidates are constant
if isempty(data)
    if isempty(fallback_data)
        error('Could not extract a plottable 1D or 2D numeric array from this HDF5 file.');
    end
    data = fallback_data;
    internal_path = fallback_path;
end
end

function list = collect_datasets(group, list)
    for i = 1:numel(group.Datasets)
        ds = group.Datasets(i);
        if strcmp(ds.Dataspace.Type, 'null')
            continue;
        end
        if strcmp(group.Name, '/')
            full_path = ['/', ds.Name];
        else
            full_path = [group.Name, '/', ds.Name];
        end
        sz = double(ds.Dataspace.Size);
        list(end + 1) = struct( ...
            'path', full_path, ...
            'num_elems', prod(sz), ...
            'effective_dims', sum(sz > 1), ...
            'class', ds.Datatype.Class);
    end
    for j = 1:numel(group.Groups)
        list = collect_datasets(group.Groups(j), list);
    end
end

function num_data = extract_numeric(raw_data)
    num_data = [];
    if isstruct(raw_data)
        fields = fieldnames(raw_data);
        for f = 1:numel(fields)
            val = raw_data.(fields{f});
            if isnumeric(val) && ~isempty(val)
                squeezed = squeeze(double(val));
                if ismatrix(squeezed)
                    num_data = squeezed;
                    return;
                end
            end
        end
    elseif isnumeric(raw_data) && ~isempty(raw_data)
        squeezed = squeeze(double(raw_data));
        if ismatrix(squeezed)
            num_data = squeezed;
        end
    end
end
