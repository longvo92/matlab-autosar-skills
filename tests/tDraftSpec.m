classdef tDraftSpec < matlab.unittest.TestCase
    % *_C is a calibration, *_MP a measurement point, the rest is left alone.
    properties
        Folder
        File
    end

    methods (TestClassSetup)
        function setup(tc)
            root = fileparts(fileparts(mfilename('fullpath')));
            tc.applyFixture(matlab.unittest.fixtures.PathFixture( ...
                fullfile(root, 'skills', 'autosar-mapping', 'scripts')));
            fix = tc.applyFixture(matlab.unittest.fixtures.WorkingFolderFixture);
            tc.Folder = fix.Folder;
            tc.File = buildNamedSwc(tc.Folder, 'NameSwc');
        end
    end

    methods (Test)
        function draftIsClassifiedAppliedAndGenerated(tc)
            tc.addTeardown(@() bdclose('all'));
            out = fullfile(tc.Folder, 'data.json');
            r = draftDataSpec(tc.File, struct('OutputFile', out));
            tc.verifyFalse(bdIsLoaded('NameSwc'));
            tc.verifyError(@() draftDataSpec(tc.File, struct('OutputFile', out)), ...
                           'draftDataSpec:exists');

            p = [r.spec.parameters{:}];
            tc.verifyEqual({p.parameter}, {'Gain_C', 'Inst_C'});
            tc.verifyEqual({p.role}, {'SharedParameter', 'PerInstanceParameter'});
            m = [r.spec.measurements{:}];
            % Virt and Virt/Gain carry one signal: the block inside is mapped.
            tc.verifyEqual(sort({m.source}), {'Delay', 'Sum:1', 'Virt/Gain:1'});
            tc.verifyEqual(sort({m.shortName}), {'Hold_MP', 'Scaled_MP', 'Sum_MP'});
            tc.verifyEqual(r.spec.dataStores{1}.shortName, 'Store_MP');
            s = [r.skipped{:}];
            tc.verifyEqual(sort({s.name}), {'In_MP', 'Mux_MP'});

            a = mapAutosarSwc(tc.File, out, struct('Mode', 'apply', 'Save', true));
            tc.assertEqual(a.status, 'APPLIED', jsonencode(a));
            again = draftDataSpec(tc.File);
            tc.verifyEqual(again.spec, r.spec);
            i = mapAutosarSwc(tc.File, out);
            tc.verifyEqual(i.status, 'IN_SYNC', jsonencode(i));

            load_system(tc.File);
            map = autosar.api.getSimulinkMapping('NameSwc');
            tc.verifyEqual(map.getParameter('Offset'), 'Auto');
            tc.verifyEqual(map.getParameter('Mode'), 'Auto');
            set_param('NameSwc', 'GenCodeOnly', 'on');
            slbuild('NameSwc');
            build = fullfile(tc.Folder, 'NameSwc_autosar_rtw');
            code = fileread(fullfile(build, 'NameSwc.c'));
            for text = {'Rte_CData_Gain_C', 'Inst_C', 'Scaled_MP', 'Sum_MP', 'Hold_MP', 'Store_MP'}
                tc.verifySubstring(code, text{1});
            end
            files = dir(fullfile(build, '**', '*.arxml'));
            xml = '';
            for k = 1:numel(files)
                xml = [xml fileread(fullfile(files(k).folder, files(k).name))]; %#ok<AGROW>
            end
            for item = {'Gain_C', 'READ-WRITE'; 'Scaled_MP', 'READ-ONLY'; ...
                        'Hold_MP', 'READ-ONLY'; 'Store_MP', 'READ-ONLY'}'
                pattern = ['<SHORT-NAME>' item{1} '</SHORT-NAME>(?:(?!</SHORT-NAME>).)*?' ...
                           '<SW-CALIBRATION-ACCESS>' item{2} '<'];
                tc.verifyNotEmpty(regexp(xml, pattern, 'once'), item{1});
            end
        end

        function conventionIsCheckedInTheSpec(tc)
            row = @(name, role, access) struct('parameters', struct('parameter', name, ...
                'role', role, 'swCalibrationAccess', access));
            meas = @(short, access) struct('measurements', struct('kind', 'signal', ...
                'source', 'Sum:1', 'role', 'StaticMemory', 'shortName', short, ...
                'swCalibrationAccess', access));
            tc.verifyEqual(count(tc, row('Gain_C', 'SharedParameter', 'ReadWrite')), 0);
            tc.verifyEqual(count(tc, row('Gain_C', 'SharedParameter', 'ReadOnly')), 1);
            tc.verifyEqual(count(tc, row('Gain_C', 'Auto', '')), 1);
            tc.verifyEqual(count(tc, row('Offset', 'SharedParameter', 'ReadWrite')), 1);
            tc.verifyEqual(count(tc, row('Offset', 'ConstantMemory', '')), 0);
            tc.verifyEqual(count(tc, meas('Sum_MP', 'ReadOnly')), 0);
            tc.verifyEqual(count(tc, meas('Sum_MP', 'ReadWrite')), 1);
            tc.verifyEqual(count(tc, meas('SumX', 'ReadOnly')), 1);
        end
    end

    methods
        function n = count(tc, spec)
            r = mapAutosarSwc(tc.File, spec);
            n = sum(cellfun(@(i) any(strcmp(i.code, ...
                {'CALIBRATION_RULE', 'MEASUREMENT_RULE'})), r.issues));
        end
    end
end

function file = buildNamedSwc(folder, name)
    new_system(name);
    closeModel = onCleanup(@() close_system(name, 0));
    types = {'OutDataTypeStr', 'single'};
    param = {'ParamDataTypeStr', 'single'};
    add_block('simulink/Sources/In1', [name '/U'], types{:}, 'SampleTime', '0.01');
    add_block('simulink/Ports & Subsystems/Subsystem', [name '/Virt']);
    delete_line([name '/Virt'], 'In1/1', 'Out1/1');
    add_block('simulink/Math Operations/Gain', [name '/Virt/Gain'], ...
              'Gain', 'Gain_C', types{:}, param{:});
    add_line([name '/Virt'], {'In1/1', 'Gain/1'}, {'Gain/1', 'Out1/1'});
    add_block('simulink/Math Operations/Gain', [name '/Inst'], ...
              'Gain', 'Inst_C', types{:}, param{:});
    add_block('simulink/Sources/Constant', [name '/Offs'], ...
              'Value', 'Offset', types{:}, 'SampleTime', '0.01');
    Simulink.defineIntEnumType('NameMode_t', {'Off', 'On'}, [0 1], ...
                                 'HeaderFile', 'Rte_Type.h');
    add_block('simulink/Sources/Constant', [name '/ModeSrc'], ...
              'Value', 'Mode', 'OutDataTypeStr', 'Enum: NameMode_t', 'SampleTime', '0.01');
    add_block('simulink/Math Operations/Add', [name '/Sum'], types{:});
    add_block('simulink/Discrete/Unit Delay', [name '/Delay'], 'StateName', 'Hold_MP');
    add_block('simulink/Signal Routing/Mux', [name '/Mux'], 'Inputs', '2');
    add_block('simulink/Signal Routing/Data Store Memory', [name '/Dsm'], ...
        'DataStoreName', 'Store_MP', types{:}, 'InitialValue', '0');
    add_block('simulink/Signal Routing/Data Store Write', [name '/Write'], ...
        'DataStoreName', 'Store_MP');
    for y = {'Y', 'YMux', 'YMode'}
        add_block('simulink/Sinks/Out1', [name '/' y{1}]);
    end
    add_line(name, {'U/1', 'Virt/1', 'Inst/1', 'Offs/1', 'Sum/1', 'Sum/1', 'Delay/1', ...
                    'Virt/1', 'Offs/1', 'Mux/1', 'ModeSrc/1'}, ...
             {'Virt/1', 'Inst/1', 'Sum/1', 'Sum/2', 'Delay/1', 'Write/1', 'Y/1', ...
              'Mux/1', 'Mux/2', 'YMux/1', 'YMode/1'});
    names = {'U', 'In_MP'; 'Virt', 'Scaled_MP'; 'Virt/Gain', 'Scaled_MP'; ...
             'Sum', 'Sum_MP'; 'Mux', 'Mux_MP'; 'Inst', 'Plain'};
    for k = 1:size(names, 1)
        handles = get_param([name '/' names{k, 1}], 'PortHandles');
        set_param(handles.Outport, 'Name', names{k, 2});
    end
    data = get_param(name, 'ModelWorkspace');
    assignin(data, 'Gain_C', Simulink.Parameter(single(2)));
    assignin(data, 'Inst_C', Simulink.Parameter(single(3)));
    assignin(data, 'Offset', Simulink.Parameter(single(1)));
    assignin(data, 'Mode', Simulink.Parameter(NameMode_t.On));
    set_param(name, 'ParameterArgumentNames', 'Inst_C');
    set_param(name, 'SystemTargetFile', 'autosar.tlc', 'SolverType', 'Fixed-step', ...
        'Solver', 'FixedStepDiscrete', 'FixedStep', '0.01');
    autosar.api.create(name, 'default');
    file = fullfile(folder, [name '.slx']);
    save_system(name, file);
end
