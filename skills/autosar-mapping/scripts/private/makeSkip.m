function item = makeSkip(name, source, reason)
%MAKESKIP An item the draft leaves out, with the reason.
    item = struct('name', name, 'source', source, 'reason', reason);
end
