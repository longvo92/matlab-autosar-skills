function a = makeAction(type, target, from, to, args)
%MAKEACTION One planned change. ARGS holds extra name-value pairs.
    if nargin < 5
        args = {};
    end
    a = struct('type', type, 'target', target, 'from', from, 'to', to, ...
               'args', {args});
end
