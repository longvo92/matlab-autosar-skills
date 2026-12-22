function port = signalPort(name, source)
%SIGNALPORT Output port handle for '<block path>:<port number>'.
    cut = find(source == ':', 1, 'last');
    block = [name '/' source(1:cut - 1)];
    number = str2double(source(cut + 1:end));
    if getSimulinkBlockHandle(block) < 0
        error('mapAutosarSwc:noBlock', 'Block ''%s'' does not exist.', block);
    end
    ports = get_param(block, 'PortHandles');
    if number > numel(ports.Outport)
        error('mapAutosarSwc:noPort', 'Block ''%s'' has %d output port(s).', ...
              block, numel(ports.Outport));
    end
    port = ports.Outport(number);
end
