function file = buildSampleSwc(folder, name, mapped)
%BUILDSAMPLESWC Create a two-rate sample SWC (10 ms / 100 ms) for the tests.
    new_system(name);
    closeModel = onCleanup(@() close_system(name, 0));
    add_block('simulink/Sources/In1', [name '/VehSpd'], ...
        'OutDataTypeStr', 'uint16', 'SampleTime', '0.01', ...
        'OutMin', '0', 'OutMax', '300');
    add_block('simulink/Math Operations/Gain', [name '/Scale'], ...
        'Gain', '2', 'OutDataTypeStr', 'uint16');
    add_block('simulink/Signal Attributes/Rate Transition', [name '/RT_Spd'], ...
        'OutPortSampleTime', '0.1', 'Integrity', 'on', 'Deterministic', 'off');
    add_block('simulink/Math Operations/Gain', [name '/Slow'], ...
        'Gain', '1', 'OutDataTypeStr', 'uint16', 'SampleTime', '0.1');
    add_block('simulink/Sinks/Out1', [name '/SpdOut'], 'OutDataTypeStr', 'uint16');
    add_line(name, 'VehSpd/1', 'Scale/1');
    add_line(name, 'Scale/1', 'RT_Spd/1');
    add_line(name, 'RT_Spd/1', 'Slow/1');
    add_line(name, 'Slow/1', 'SpdOut/1');
    set_param(name, 'SystemTargetFile', 'autosar.tlc', ...
        'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', ...
        'FixedStep', '0.01', 'EnableMultiTasking', 'on');
    if mapped
        autosar.api.create(name, 'default');
    end
    file = fullfile(folder, [name '.slx']);
    save_system(name, file);
end
