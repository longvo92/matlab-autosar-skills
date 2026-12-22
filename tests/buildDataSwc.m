function file = buildDataSwc(folder, name)
%BUILDDATASWC Mapped sample SWC with calibration parameters, a signal, a state,
%   a data store and a Function Caller.
    new_system(name);
    closeModel = onCleanup(@() close_system(name, 0));
    add_block('simulink/Sources/In1', [name '/U'], ...
        'OutDataTypeStr', 'single', 'SampleTime', '0.01');
    add_block('simulink/Ports & Subsystems/Subsystem', [name '/Ctrl']);
    delete_line([name '/Ctrl'], 'In1/1', 'Out1/1');
    types = {'ParamDataTypeStr', 'single', 'OutDataTypeStr', 'single'};
    add_block('simulink/Math Operations/Gain', [name '/Ctrl/Gain'], 'Gain', 'K_Gain_C', types{:});
    add_block('simulink/Math Operations/Gain', [name '/Ctrl/Trim'], 'Gain', 'K_Trim_C', types{:});
    add_block('simulink/Math Operations/Gain', [name '/Ctrl/Base'], 'Gain', 'K_Base', types{:});
    add_block('simulink/Discrete/Unit Delay', [name '/Ctrl/Hold']);
    add_line([name '/Ctrl'], {'In1/1', 'Gain/1', 'Trim/1', 'Base/1', 'Hold/1'}, ...
             {'Gain/1', 'Trim/1', 'Base/1', 'Hold/1', 'Out1/1'});
    add_block('simulink/Sinks/Out1', [name '/Y'], 'OutDataTypeStr', 'single');
    add_block('simulink/Signal Routing/Data Store Memory', [name '/Odo'], ...
        'DataStoreName', 'Odo', 'OutDataTypeStr', 'single', 'InitialValue', '0');
    add_block('simulink/Signal Routing/Data Store Write', [name '/WriteOdo'], ...
        'DataStoreName', 'Odo');
    add_block('simulink/User-Defined Functions/Function Caller', [name '/Call'], ...
        'FunctionPrototype', 'y = ReadCfg(u)', ...
        'InputArgumentSpecifications', 'single(1)', ...
        'OutputArgumentSpecifications', 'single(1)');
    add_line(name, {'U/1', 'Ctrl/1', 'Ctrl/1', 'Call/1'}, ...
             {'Ctrl/1', 'WriteOdo/1', 'Call/1', 'Y/1'});
    data = get_param(name, 'ModelWorkspace');
    assignin(data, 'K_Gain_C', Simulink.Parameter(single(2)));
    assignin(data, 'K_Trim_C', Simulink.Parameter(single(3)));
    assignin('base', 'K_Base', Simulink.Parameter(single(1)));
    set_param(name, 'ParameterArgumentNames', 'K_Trim_C');
    set_param(name, 'SystemTargetFile', 'autosar.tlc', 'SolverType', 'Fixed-step', ...
        'Solver', 'FixedStepDiscrete', 'FixedStep', '0.01');
    autosar.api.create(name, 'default');
    file = fullfile(folder, [name '.slx']);
    save_system(name, file);
end
