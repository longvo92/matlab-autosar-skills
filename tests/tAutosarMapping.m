classdef tAutosarMapping < matlab.unittest.TestCase
    properties
        Folder
        Source
        SourceUnmapped
        Spec
    end

    methods (TestClassSetup)
        function setup(tc)
            root = fileparts(fileparts(mfilename('fullpath')));
            skill = fullfile(root, 'skills', 'autosar-mapping');
            tc.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(skill, 'scripts')));
            fix = tc.applyFixture(matlab.unittest.fixtures.WorkingFolderFixture);
            tc.Folder = fix.Folder;
            mkdir('src');
            tc.Source = buildSampleSwc(fullfile(tc.Folder, 'src'), 'MapSwc', true);
            tc.SourceUnmapped = buildSampleSwc(fullfile(tc.Folder, 'src'), 'RawSwc', false);
            tc.Spec = readMappingSpec(fullfile(skill, 'templates', 'mapping_template.json'));
        end
    end

    methods (TestMethodTeardown)
        function closeModels(~)
            bdclose('all');
        end
    end

    methods (Test)
        function previewChangesNothing(tc)
            file = tc.copyModel(tc.Source);
            before = fileBytes(file);
            r = mapAutosarSwc(file, tc.Spec);
            tc.verifyEqual(r.status, 'CHANGES_PENDING');
            tc.verifyNotEmpty(r.actions);
            tc.verifyEqual(fileBytes(file), before);
            tc.verifyFalse(bdIsLoaded('MapSwc'));

            load_system(file);
            mapAutosarSwc('MapSwc', tc.Spec);
            tc.verifyEqual(get_param('MapSwc', 'Dirty'), 'off');
        end

        function applySavesAndIsIdempotent(tc)
            file = tc.copyModel(tc.Source);
            before = fileBytes(file);
            r = mapAutosarSwc(file, tc.Spec, struct('Mode', 'apply', ...
                'Save', true, 'RemoveUnused', true));
            tc.verifyEqual(r.status, 'APPLIED', jsonencode(r));
            tc.verifyEqual(r.validation.state, 'PASS');
            tc.verifyEqual(fileBytes(r.backup), before);

            % Read back with the MathWorks API, not with the engine.
            load_system(file);
            map = autosar.api.getSimulinkMapping('MapSwc');
            props = autosar.api.getAUTOSARProperties('MapSwc');
            [p, e, m] = map.getInport('VehSpd');
            tc.verifyEqual({p, e, m}, {'Rp_VehSpd', 'VehSpd', 'ImplicitReceive'});
            [p, e, m] = map.getOutport('SpdOut');
            tc.verifyEqual({p, e, m}, {'Pp_SpdOut', 'SpdOut', 'ImplicitSend'});
            tc.verifyEqual(map.getFunction('Periodic:D2'), 'SpdCtrl_100ms');
            [irv, mode] = map.getDataTransfer('MapSwc/RT_Spd');
            tc.verifyEqual({irv, char(mode)}, {'Irv_Spd', 'Explicit'});
            tc.verifyEqual(sort(props.find([], 'SenderReceiverInterface', ...
                'PathType', 'FullyQualified')), ...
                {'/Company/Interfaces/IfSpdOut', '/Company/Interfaces/IfVehSpd'});
            close_system('MapSwc', 0);

            r = mapAutosarSwc(file, tc.Spec);
            tc.verifyEqual(r.status, 'IN_SYNC');
            tc.verifyEqual(r.validation.state, 'PASS');
            tc.verifyEmpty(r.unused);
        end

        function applyWithoutSaveStaysInMemory(tc)
            file = tc.copyModel(tc.Source);
            before = fileBytes(file);
            r = mapAutosarSwc(file, tc.Spec, struct('Mode', 'apply'));
            tc.verifyEqual(r.status, 'APPLIED');
            tc.verifyTrue(any(strcmp(codes(r), 'NOT_SAVED')));
            tc.verifyNotEmpty(r.unused);
            tc.verifyEqual(get_param('MapSwc', 'Dirty'), 'on');
            tc.verifyEqual(fileBytes(file), before);

            r = mapAutosarSwc('MapSwc', tc.Spec, struct('Mode', 'apply'));
            tc.verifyEqual(r.status, 'BLOCKED');
            tc.verifyTrue(any(strcmp(codes(r), 'UNSAVED_CHANGES')));
        end

        function unmappedModelNeedsOptIn(tc)
            file = tc.copyModel(tc.SourceUnmapped);
            r = mapAutosarSwc(file, tc.Spec, struct('Mode', 'apply'));
            tc.verifyEqual(r.status, 'BLOCKED');
            tc.verifyTrue(any(strcmp(codes(r), 'NOT_MAPPED')));
            r = mapAutosarSwc(file, tc.Spec, struct('CreateDefault', true));
            tc.verifyEqual(r.status, 'CHANGES_PENDING');
            r = mapAutosarSwc(file, tc.Spec, struct('Mode', 'apply', ...
                'CreateDefault', true, 'Save', true));
            tc.verifyEqual(r.status, 'APPLIED', jsonencode(r));
        end

        function conflictsBlockApply(tc)
            file = tc.copyModel(tc.Source);
            before = fileBytes(file);
            s = tc.Spec;
            s.ports(1).block = 'Missing';
            tc.verifyBlocked(file, s, 'BLOCK_NOT_FOUND');
            s = tc.Spec;
            s.runnables(2).periodMs = 20;
            tc.verifyBlocked(file, s, 'PERIOD_MISMATCH');
            s = tc.Spec;
            s.runnables(1).name = 'MapSwc_Step';
            tc.verifyBlocked(file, s, 'RUNNABLE_NAME_TAKEN');
            s = tc.Spec;
            s.runnables(2).functionName = 'Periodic:D9';
            tc.verifyBlocked(file, s, 'FUNCTION_NOT_FOUND');
            s = tc.Spec;
            s.ports(1).port = 'SpdOut';
            tc.verifyBlocked(file, s, 'PORT_KIND_CONFLICT');
            s = tc.Spec;
            s.dataTransfers(1).source = 'RT_Missing';
            tc.verifyBlocked(file, s, 'TRANSFER_NOT_FOUND');
            rules = tc.rulesWith('readOnlyPackages', {{'/Company'}});
            tc.verifyBlocked(file, tc.Spec, 'READ_ONLY_INTERFACE', rules);
            tc.verifyEqual(fileBytes(file), before);
        end

        function apiFailureRollsBack(tc)
            file = tc.copyModel(tc.Source);
            load_system(file);
            rules = tc.rulesWith('senderAccessModes', {{'Bogus'}});
            s = tc.Spec;
            s.ports(2).accessMode = 'Bogus';
            r = mapAutosarSwc('MapSwc', s, struct('Mode', 'apply', ...
                'Save', true, 'RulesFile', rules));
            tc.verifyEqual(r.status, 'FAILED_ROLLED_BACK');
            tc.verifyFalse(r.saved);
            tc.verifyOriginalMapping();
        end

        function validationFailureRollsBack(tc)
            file = tc.copyModel(tc.Source);
            load_system(file);
            props = autosar.api.getAUTOSARProperties('MapSwc');
            props.add('/Components/MapSwc/Behavior', 'IRV', 'Orphan');
            save_system('MapSwc');
            r = mapAutosarSwc('MapSwc', tc.Spec, struct('Mode', 'apply', 'Save', true));
            tc.verifyEqual(r.status, 'FAILED_ROLLED_BACK');
            tc.verifyEqual(r.validation.state, 'FAIL');
            tc.verifyNotEmpty(r.validation.messages);
            tc.verifyOriginalMapping();
        end

        function swappedPortsAreRemapped(tc)
            % Two blocks exchange ports: neither port may be renamed.
            file = fullfile(tc.Folder, 'SwapSwc.slx');
            buildTwoInputSwc(file);
            s = struct('ports', [ ...
                portRow('A', 'B', '/Interfaces/B', 'B'), ...
                portRow('B', 'A', '/Interfaces/A', 'A')]);
            r = mapAutosarSwc(file, s, struct('Mode', 'apply', 'Save', true));
            tc.verifyEqual(r.status, 'APPLIED', jsonencode(r));
            load_system(file);
            map = autosar.api.getSimulinkMapping('SwapSwc');
            tc.verifyEqual(map.getInport('A'), 'B');
            tc.verifyEqual(map.getInport('B'), 'A');
        end

        function interfaceChangeKeepsElement(tc)
            file = fullfile(tc.Folder, 'IfSwc.slx');
            buildTwoInputSwc(file);
            s = struct('ports', portRow('A', 'A', '/Company/IfA', 'A'));
            r = mapAutosarSwc(file, s, struct('Mode', 'apply', 'Save', true));
            tc.verifyEqual(r.status, 'APPLIED', jsonencode(r));
            r = mapAutosarSwc(file, s);
            tc.verifyEqual(r.status, 'IN_SYNC', jsonencode(r));
        end

        function runnablesOnlySpecLeavesPortsAlone(tc)
            file = tc.copyModel(tc.Source);
            s = struct('runnables', struct('functionName', 'Initialize', 'name', 'Boot'));
            r = mapAutosarSwc(file, s, struct('Mode', 'apply', 'Save', true, ...
                'RemoveUnused', true));
            tc.verifyEqual(r.status, 'APPLIED', jsonencode(r));
            tc.verifyEqual(sort(cellfun(@(a) a.type, r.actions, 'UniformOutput', false)), ...
                           {'renameRunnable', 'setSymbol'});
        end

        function sharedPortNeedsAllBlocks(tc)
            file = fullfile(tc.Folder, 'ShrSwc.slx');
            buildBusSwc(file);
            s = struct('ports', portRow('Spd', 'Veh', '/Company/IfVeh', 'Spd'));
            tc.verifyBlocked(file, s, 'SHARED_PORT');
        end

        function busElementPortsShareOnePort(tc)
            file = fullfile(tc.Folder, 'BusSwc.slx');
            buildBusSwc(file);
            s = struct('ports', [ ...
                portRow('Spd', 'Rp_Veh', '/Company/IfVeh', 'Spd'), ...
                portRow('Gear', 'Rp_Veh', '/Company/IfVeh', 'Gear')]);
            tc.verifyBlocked(file, s, 'BUS_PORT_NAME');

            [s.ports.port] = deal('Veh');
            [s.ports.accessMode] = deal('ExplicitReceive');
            r = mapAutosarSwc(file, s, struct('Mode', 'apply', 'Save', true));
            tc.verifyEqual(r.status, 'APPLIED', jsonencode(r));
            r = mapAutosarSwc(file, s);
            tc.verifyEqual(r.status, 'IN_SYNC', jsonencode(r));
        end
    end

    methods
        function file = copyModel(tc, source)
            work = tempname(tc.Folder);
            mkdir(work);
            copyfile(source, work);
            [~, n, x] = fileparts(source);
            file = fullfile(work, [n x]);
        end

        function verifyBlocked(tc, file, spec, code, rules)
            o = struct('Mode', 'apply', 'Save', true);
            if nargin > 4
                o.RulesFile = rules;
            end
            r = mapAutosarSwc(file, spec, o);
            tc.verifyEqual(r.status, 'BLOCKED', code);
            tc.verifyTrue(any(strcmp(codes(r), code)), jsonencode(r.issues));
        end

        function verifyOriginalMapping(tc)
            tc.verifyEqual(get_param('MapSwc', 'Dirty'), 'off');
            map = autosar.api.getSimulinkMapping('MapSwc');
            tc.verifyEqual(map.getInport('VehSpd'), 'VehSpd');
            tc.verifyEqual(map.getFunction('Periodic:D1'), 'MapSwc_Step');
        end

        function file = rulesWith(tc, field, value)
            root = fileparts(fileparts(mfilename('fullpath')));
            rules = jsondecode(fileread(fullfile(root, 'skills', ...
                'autosar-mapping', 'rules', 'autosar_rules.json')));
            rules.(field) = value{1};
            file = [tempname(tc.Folder) '.json'];
            fid = fopen(file, 'w');
            fprintf(fid, '%s', jsonencode(rules));
            fclose(fid);
        end
    end
end

function row = portRow(block, port, interface, element)
    row = struct('block', block, 'direction', 'in', 'port', port, ...
        'interface', interface, 'element', element, 'accessMode', 'ImplicitReceive');
end

function out = codes(r)
    out = cellfun(@(i) i.code, r.issues, 'UniformOutput', false);
end

function buildTwoInputSwc(file)
    [~, name] = fileparts(file);
    new_system(name);
    for b = {'A', 'B'}
        add_block('simulink/Sources/In1', [name '/' b{1}], ...
            'OutDataTypeStr', 'uint8', 'SampleTime', '0.01');
        add_block('simulink/Sinks/Out1', [name '/Out' b{1}]);
        add_line(name, [b{1} '/1'], ['Out' b{1} '/1']);
    end
    finishModel(name, file);
end

function buildBusSwc(file)
    [~, name] = fileparts(file);
    new_system(name);
    add_block('simulink/Ports & Subsystems/In Bus Element', [name '/Spd'], ...
        'PortName', 'Veh', 'Element', 'Spd');
    add_block([name '/Spd'], [name '/Gear'], 'Element', 'Gear');
    for b = {'Spd', 'Gear'}
        set_param([name '/' b{1}], 'OutDataTypeStr', 'uint8', 'SampleTime', '0.01');
        add_block('simulink/Sinks/Out1', [name '/Out' b{1}]);
        add_line(name, [b{1} '/1'], ['Out' b{1} '/1']);
    end
    finishModel(name, file);
end

function finishModel(name, file)
    set_param(name, 'SystemTargetFile', 'autosar.tlc', 'SolverType', 'Fixed-step', ...
        'Solver', 'FixedStepDiscrete', 'FixedStep', '0.01');
    autosar.api.create(name, 'default');
    save_system(name, file);
    close_system(name, 0);
end

function bytes = fileBytes(file)
    fid = fopen(file);
    closeFile = onCleanup(@() fclose(fid));
    bytes = fread(fid, inf, '*uint8');
end
