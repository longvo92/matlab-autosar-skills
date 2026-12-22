function ports = currentPorts(name, map)
%CURRENTPORTS Mapping of the root data ports.
    ports = struct('block', {}, 'direction', {}, 'port', {}, ...
                   'element', {}, 'accessMode', {}, 'isBus', {});
    sides = {'in', 'Inport'; 'out', 'Outport'};
    for s = 1:2
        for b = rootBlocks(name, sides{s, 2})
            [port, element, mode] = map.(['get' sides{s, 2}])(b{1});
            ports(end + 1) = struct('block', b{1}, 'direction', sides{s, 1}, ...
                'port', char(port), 'element', char(element), 'accessMode', char(mode), ...
                'isBus', strcmp(get_param(find_system(name, 'SearchDepth', 1, ...
                    'BlockType', sides{s, 2}, 'Name', b{1}), 'IsBusElementPort'), 'on'));
        end
    end
end
