function [plan, issues] = planInterface(reg, item, kind, path, member, signature)
%PLANINTERFACE Add the interface or its member (element, operation) if missing.
%   KIND is 'data', 'operation' or 'parameter'. ARGUMENTS is an N-by-2 cell
%   array of name and direction, used only for a new operation.
    plan = {};
    issues = {};
    if ~reg.interfaces.isKey(path)
        reg.interfaces(path) = struct('kind', kind, 'members', {{}});
        plan{end + 1} = makeAction('addInterface', path, '', kind);
    end
    entry = reg.interfaces(path);
    if ~strcmp(entry.kind, kind)
        issues = {makeIssue('error', 'INTERFACE_KIND_CONFLICT', item, ...
            sprintf('Interface %s already exists as kind ''%s''.', path, entry.kind))};
        return
    end
    if ~any(strcmp(entry.members, member))
        entry.members{end + 1} = member;
        reg.interfaces(path) = entry;
        if strcmp(kind, 'operation')
            plan{end + 1} = makeAction('addOperation', path, '', member, ...
                                       reshape(signature.', 1, []));
        else
            plan{end + 1} = makeAction('addElement', path, '', member);
        end
    end
    if ~isempty(plan)
        for k = 1:numel(reg.readOnly)
            if startsWith(path, [reg.readOnly{k} '/'])
                issues{end + 1} = makeIssue('error', 'READ_ONLY_INTERFACE', path, ...
                    sprintf('Package %s is read-only; get the change from its owner.', ...
                            reg.readOnly{k})); %#ok<AGROW>
            end
        end
    end
end
