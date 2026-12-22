function [plan, issues, reset] = planPort(reg, item, kind, name, interface, now, exclusive)
%PLANPORT Reuse, rename or add a component port.
%   NOW is the port the item uses today; it is renamed when EXCLUSIVE is true
%   and the specification does not need the old name. RESET is true when the
%   interface of an existing port changes, which unmaps everything on it.
    plan = {};
    issues = {};
    reset = false;
    path = [reg.component '/' name];
    if ~reg.ports.isKey(name)
        rename = exclusive && ~isempty(now) && reg.ports.isKey(now) && ...
            strcmp(reg.ports(now).kind, kind) && ~any(strcmp(reg.wantedPorts, now));
        if ~rename
            plan = {makeAction('addPort', path, kind, interface)};
            reg.ports(name) = struct('kind', kind, 'interface', interface);
            return
        end
        plan{end + 1} = makeAction('renamePort', [reg.component '/' now], now, name);
        reg.ports(name) = reg.ports(now);
        reg.ports.remove(now);
    end
    entry = reg.ports(name);
    if ~strcmp(entry.kind, kind)
        issues = {makeIssue('error', 'PORT_KIND_CONFLICT', item, ...
            sprintf('Port ''%s'' already exists as kind ''%s''.', name, entry.kind))};
        return
    end
    if ~strcmp(entry.interface, interface)
        plan{end + 1} = makeAction('setInterface', path, entry.interface, interface);
        entry.interface = interface;
        reg.ports(name) = entry;
        reset = true;
    end
end
