function buildExportSwc(file, sampleTime)
%BUILDEXPORTSWC Mapped export-function SWC with a Simulink Function 'f'.
    [~, n] = fileparts(file);
    new_system(n);
    add_block('simulink/Sources/In1', [n '/Trig'], 'OutputFunctionCall', 'on', ...
        'SampleTime', sampleTime);
    add_block('simulink/Ports & Subsystems/Function-Call Subsystem', [n '/Run']);
    add_block('simulink/Sources/In1', [n '/U'], 'OutDataTypeStr', 'uint8');
    add_block('simulink/Sinks/Out1', [n '/Y'], 'OutDataTypeStr', 'uint8');
    add_line(n, {'Trig/1', 'U/1', 'Run/1'}, {'Run/Trigger', 'Run/1', 'Y/1'});
    add_block('simulink/User-Defined Functions/Simulink Function', [n '/Srv']);
    set_param([n '/Srv/f'], 'FunctionVisibility', 'global');
    set_param([n '/Srv/u'], 'OutDataTypeStr', 'uint8');
    set_param([n '/Srv/y'], 'OutDataTypeStr', 'uint8');
    set_param(n, 'SystemTargetFile', 'autosar.tlc', 'SolverType', 'Fixed-step', ...
        'Solver', 'FixedStepDiscrete', 'FixedStep', 'auto', 'IsExportFunctionModel', 'on');
    autosar.api.create(n, 'default');
    save_system(n, file);
    close_system(n, 0);
end
