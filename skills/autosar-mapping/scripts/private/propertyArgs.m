function args = propertyArgs(item, fields)
%PROPERTYARGS Name-value pairs of the filled-in fields, with API spelling.
    args = {};
    for f = fields
        value = item.(f{1});
        if ~isempty(value)
            args = [args, {[upper(f{1}(1)) f{1}(2:end)], value}]; %#ok<AGROW>
        end
    end
end
