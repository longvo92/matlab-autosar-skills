classdef tDataMapping < matlab.unittest.TestCase
    properties
        Folder
        Source
    end

    methods (TestClassSetup)
        function setup(tc)
            root = fileparts(fileparts(mfilename('fullpath')));
            for skill = {'autosar-mapping', 'model-inspect'}
                tc.applyFixture(matlab.unittest.fixtures.PathFixture( ...
                    fullfile(root, 'skills', skill{1}, 'scripts')));
            end
            fix = tc.applyFixture(matlab.unittest.fixtures.WorkingFolderFixture);
            tc.Folder = fix.Folder;
            mkdir('src');
            tc.Source = buildDataSwc(fullfile(tc.Folder, 'src'), 'DataSwc');
        end
    end

    methods (TestMethodTeardown)
        function closeModels(~)
            bdclose('all');
        end
    end

    methods (Test)
        function appliesEverySection(tc)
            file = tc.copyModel();
            r = mapAutosarSwc(file, dataSpec(), struct('Mode', 'apply', ...
                'Save', true, 'RemoveUnused', true));
            tc.assertEqual(r.status, 'APPLIED', jsonencode(r));

            % Read back with the MathWorks API, not with the engine.
            load_system(file);
            map = autosar.api.getSimulinkMapping('DataSwc');
            props = autosar.api.getAUTOSARProperties('DataSwc');
            tc.verifyEqual(map.getParameter('K_Gain_C'), 'SharedParameter');
            tc.verifyEqual(map.getParameter('K_Gain_C', 'SwAddrMethod'), 'CALIB');
            tc.verifyEqual(map.getParameter('K_Trim_C', 'DataElement'), 'Trim');
            h = get_param('DataSwc/Ctrl/Gain', 'PortHandles');
            tc.verifyEqual(map.getSignal(h.Outport, 'ShortName'), 'Gain_MP');
            tc.verifyEqual(map.getState('DataSwc/Ctrl/Hold'), 'StaticMemory');
            tc.verifyEqual(map.getDataStore('DataSwc/Odo', 'NeedsNVRAMAccess'), 'true');
            [port, operation] = map.getFunctionCaller('ReadCfg');
            tc.verifyEqual({port, operation}, {'Rp_Cfg', 'Read'});
            [~, method, dataMethod] = map.getFunction('Periodic');
            tc.verifyEqual({method, dataMethod}, {'CODE_FAST', 'VAR'});
            tc.verifyEqual(map.getInternalDataPackaging(), 'PrivateStructure');
            args = props.find('/Company/Interfaces/IfCfg/Read', 'ArgumentData', ...
                              'PathType', 'FullyQualified');
            tc.verifyEqual(cellfun(@(p) props.get(p, 'Direction'), sort(args), ...
                                   'UniformOutput', false), {'In', 'Out'});
            tc.verifyEmpty(props.find([], 'ClientServerInterface', ...
                                      'Name', 'ReadCfg'));
            close_system('DataSwc', 0);

            again = mapAutosarSwc(file, dataSpec());
            tc.verifyEqual(again.status, 'IN_SYNC', jsonencode(again));

            seen = inspectModel(file);
            tc.verifyEqual(seen.status, 'OK', jsonencode(seen.sectionErrors));
            tc.verifyEqual(seen.autosar.signals{1}.source, 'DataSwc/Ctrl/Gain:1');
            tc.verifyEqual(seen.autosar.functionCallers{1}.port, 'Rp_Cfg');
            tc.verifyEqual(numel(seen.autosar.parameters), 2);
        end

        function changesOnlyFilledInProperties(tc)
            file = tc.copyModel();
            s = struct('parameters', struct('parameter', 'K_Gain_C', ...
                'role', 'SharedParameter', 'swCalibrationAccess', 'ReadOnly'));
            o = struct('Mode', 'apply', 'Save', true);
            r = mapAutosarSwc(file, s, o);
            tc.verifyEqual(r.status, 'APPLIED', jsonencode(r));
            s.parameters = rmfield(s.parameters, 'swCalibrationAccess');
            s.parameters.longName = 'Gain';
            r = mapAutosarSwc(file, s, o);
            tc.verifyEqual(r.status, 'APPLIED', jsonencode(r));
            load_system(file);
            map = autosar.api.getSimulinkMapping('DataSwc');
            tc.verifyEqual(map.getParameter('K_Gain_C', 'SwCalibrationAccess'), 'ReadOnly');
            tc.verifyEqual(map.getParameter('K_Gain_C', 'LongName'), 'Gain');
        end

        function interfaceChangeKeepsParameterAndCaller(tc)
            file = tc.copyModel();
            o = struct('Mode', 'apply', 'Save', true, 'RemoveUnused', true);
            s = dataSpec();
            r = mapAutosarSwc(file, s, o);
            tc.assertEqual(r.status, 'APPLIED', jsonencode(r));
            s.parameters{2}.interface = '/Company/Interfaces/IfCal2';
            s.functionCalls.interface = '/Company/Interfaces/IfCfg2';
            r = mapAutosarSwc(file, s, o);
            tc.verifyEqual(r.status, 'APPLIED', jsonencode(r));
        end

        function conflictsBlockApply(tc)
            file = tc.copyModel();
            before = fileBytes(file);
            s = dataSpec();
            s.parameters{1}.parameter = 'K_Base';
            tc.verifyBlocked(file, s, 'PARAMETER_NOT_FOUND');
            s = dataSpec();
            s.parameters{1}.role = 'PerInstanceParameter';
            tc.verifyBlocked(file, s, 'ROLE_NEEDS_ARGUMENT');
            s = dataSpec();
            s.parameters{1}.swAddrMethod = 'NOPE';
            tc.verifyBlocked(file, s, 'SWADDRMETHOD_NOT_FOUND');
            s = dataSpec();
            s.swAddrMethods(1).path = '/Other/CODE';
            tc.verifyBlocked(file, s, 'SWADDRMETHOD_CONFLICT');
            s = dataSpec();
            s.measurements{1}.source = 'Ctrl/Gain:2';
            tc.verifyBlocked(file, s, 'SOURCE_NOT_FOUND');
            s = dataSpec();
            s.measurements{2}.source = 'Ctrl/Gain';
            tc.verifyBlocked(file, s, 'SOURCE_NOT_FOUND');
            s = dataSpec();
            s.dataStores.block = 'Nope';
            tc.verifyBlocked(file, s, 'SOURCE_NOT_FOUND');
            s = dataSpec();
            s.dataStores.role = 'StaticMemory';
            tc.verifyBlocked(file, s, 'NVRAM_NEEDS_PIM');
            s = dataSpec();
            s.dataStores.shortName = 'Gain_MP';
            tc.verifyBlocked(file, s, 'DUPLICATE_SHORT_NAME');
            s = dataSpec();
            s.functionCalls.functionName = 'Nope';
            tc.verifyBlocked(file, s, 'CALL_NOT_FOUND');
            s = dataSpec();
            s.functionCalls.port = 'Rp_Cal';
            tc.verifyBlocked(file, s, 'PORT_CONFLICT');
            s = dataSpec();
            s.functionCalls.interface = '/Interfaces/U';
            tc.verifyBlocked(file, s, 'INTERFACE_KIND_CONFLICT');
            s = dataSpec();
            s.parameters{1}.role = 'Auto';
            tc.verifyBlocked(file, s, 'AUTO_HAS_NO_PROPERTIES');
            tc.verifyEqual(fileBytes(file), before);
        end

        function exportFunctionModelWithServer(tc)
            file = fullfile(tc.Folder, 'ExpSwc.slx');
            buildExportSwc(file, '0.01');
            s = struct();
            s.runnables = [ ...
                struct('functionName', 'ExportedFunction:Trig', 'name', 'Run_20ms', 'periodMs', 20), ...
                struct('functionName', 'SimulinkFunction:f', 'name', 'GetVal', 'periodMs', [])];
            s.functionCalls = struct('functionName', 'f', 'role', 'server', ...
                'port', 'Pp_Val', 'interface', '/Company/Interfaces/IfVal', 'operation', 'GetVal');
            r = mapAutosarSwc(file, s, struct('Mode', 'apply', 'Save', true, ...
                'RemoveUnused', true));
            tc.assertEqual(r.status, 'APPLIED', jsonencode(r));
            load_system(file);
            props = autosar.api.getAUTOSARProperties('ExpSwc');
            e = props.find([], 'OperationInvokedEvent', 'PathType', 'FullyQualified');
            tc.verifyEqual(props.get(e{1}, 'Trigger'), 'Pp_Val.GetVal');
            e = props.find([], 'TimingEvent', 'PathType', 'FullyQualified');
            tc.verifyEqual(props.get(e{1}, 'Period'), 0.02, 'AbsTol', 1e-12);
            seen = inspectModel('ExpSwc');
            tc.verifyEqual(seen.status, 'OK', jsonencode(seen.sectionErrors));
            close_system('ExpSwc', 0);
            r = mapAutosarSwc(file, s);
            tc.verifyEqual(r.status, 'IN_SYNC', jsonencode(r));

            % A trigger without a rate has no TimingEvent that could be set.
            file = fullfile(tc.Folder, 'AperSwc.slx');
            buildExportSwc(file, '-1');
            tc.verifyBlocked(file, s, 'NO_TIMING_EVENT');
        end
    end

    methods
        function file = copyModel(tc)
            work = tempname(tc.Folder);
            mkdir(work);
            copyfile(tc.Source, work);
            file = fullfile(work, 'DataSwc.slx');
        end

        function verifyBlocked(tc, file, spec, code)
            r = mapAutosarSwc(file, spec, struct('Mode', 'apply', 'Save', true));
            tc.verifyEqual(r.status, 'BLOCKED', code);
            found = cellfun(@(i) i.code, r.issues, 'UniformOutput', false);
            tc.verifyTrue(any(strcmp(found, code)), jsonencode(r.issues));
        end
    end
end

function bytes = fileBytes(file)
    fid = fopen(file);
    closeFile = onCleanup(@() fclose(fid));
    bytes = fread(fid, inf, '*uint8');
end
