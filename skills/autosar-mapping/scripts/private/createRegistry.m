function reg = createRegistry(props, spec, rules)
%CREATEREGISTRY Snapshot of AUTOSAR ports and interfaces for planning.
%   The maps are handles, so the plan functions keep the snapshot in step with
%   the changes they plan. Nothing is written to the model.
    reg = struct();
    reg.component = props.get('XmlOptions', 'ComponentQualifiedName');
    reg.behavior = props.get(reg.component, 'Behavior', 'PathType', 'FullyQualified');
    reg.readOnly = rules.readOnlyPackages;
    reg.ports = containers.Map('KeyType', 'char', 'ValueType', 'any');
    reg.interfaces = containers.Map('KeyType', 'char', 'ValueType', 'any');
    reg.wantedPorts = unique([{spec.ports.port}, {spec.functionCalls.port}, ...
                              {spec.parameters.port}]);

    kinds = {'receiver', 'DataReceiverPort'; 'sender', 'DataSenderPort'; ...
             'client', 'ClientPort'; 'server', 'ServerPort'; ...
             'parameter', 'ParameterReceiverPort'; ...
             'other', 'RequiredPort'; 'other', 'ProvidedPort'};
    for k = 1:size(kinds, 1)
        for name = lastPart(props.find([], kinds{k, 2}, 'PathType', 'FullyQualified'))
            if ~reg.ports.isKey(name{1})
                interface = props.get([reg.component '/' name{1}], 'Interface', ...
                                      'PathType', 'FullyQualified');
                reg.ports(name{1}) = struct('kind', kinds{k, 1}, 'interface', interface);
            end
        end
    end

    categories = {'data', 'SenderReceiverInterface', 'FlowData'; ...
                  'operation', 'ClientServerInterface', 'Operation'; ...
                  'parameter', 'ParameterInterface', 'ParameterData'};
    for k = 1:size(categories, 1)
        for path = reshape(props.find([], categories{k, 2}, 'PathType', 'FullyQualified'), 1, [])
            members = lastPart(props.find(path{1}, categories{k, 3}, 'PathType', 'FullyQualified'));
            reg.interfaces(path{1}) = struct('kind', categories{k, 1}, 'members', {members});
        end
    end
end
