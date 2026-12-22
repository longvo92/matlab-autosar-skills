classdef tInitSpec < matlab.unittest.TestCase
    properties
        Folder
    end

    methods (TestClassSetup)
        function setup(tc)
            root = fileparts(fileparts(mfilename('fullpath')));
            tc.applyFixture(matlab.unittest.fixtures.PathFixture( ...
                fullfile(root, 'skills', 'autosar-mapping', 'scripts')));
            fix = tc.applyFixture(matlab.unittest.fixtures.WorkingFolderFixture);
            tc.Folder = fix.Folder;
        end
    end

    methods (TestMethodTeardown)
        function closeModels(~)
            bdclose('all');
        end
    end

    methods (Test)
        function unmappedModelToAppliedMapping(tc)
            file = buildSampleSwc(tc.Folder, 'InitRaw', false);
            before = fileBytes(file);
            out = fullfile(tc.Folder, 'raw.xlsx');
            r = initMappingSpec(file, struct('OutputFile', out));
            tc.verifyTrue(r.needsDefault);
            tc.verifyEmpty(r.issues, jsonencode(r.issues));
            tc.verifyFalse(bdIsLoaded('InitRaw'));
            tc.verifyEqual(fileBytes(file), before);
            tc.verifyError(@() initMappingSpec(file, struct('OutputFile', out)), ...
                           'initMappingSpec:exists');

            s = readMappingSpec(out);
            tc.verifyEqual(s.ports(1).port, 'Rp_VehSpd');
            tc.verifyEqual(s.ports(2).interface, '/Company/Interfaces/IfSpdOut');
            tc.verifyEqual({s.runnables.name}, {'InitRaw_Init', 'InitRaw_10ms', 'InitRaw_100ms'});
            tc.verifyEqual(s.runnables(3).periodMs, 100);
            tc.verifyEqual(s.dataTransfers.source, 'RT_Spd');
            tc.verifyEqual(s.dataTransfers.irv, 'Irv_RT_Spd');

            a = mapAutosarSwc(file, out, struct('Mode', 'apply', 'Save', true, ...
                'CreateDefault', true, 'RemoveUnused', true));
            tc.assertEqual(a.status, 'APPLIED', jsonencode(a));
            again = initMappingSpec(file);
            tc.verifyFalse(again.needsDefault);
            tc.verifyEqual(readMappingSpec(again.spec), s);
        end

        function loadedModelIsLeftAsFound(tc)
            file = buildSampleSwc(tc.Folder, 'InitOpen', false);
            load_system(file);
            initMappingSpec('InitOpen');
            tc.verifyTrue(bdIsLoaded('InitOpen'));
            tc.verifyEqual(get_param('InitOpen', 'Dirty'), 'off');
            tc.verifyError(@() autosar.api.getAUTOSARProperties('InitOpen'), ...
                'Simulink:Engine:RTWCGAutosarEmptyConfigurationError');
            set_param('InitOpen/Scale', 'Gain', '4');
            tc.verifyError(@() initMappingSpec('InitOpen'), 'initMappingSpec:unsaved');
            tc.verifyEqual(get_param('InitOpen/Scale', 'Gain'), '4');
        end

        function draftCoversCallsAndData(tc)
            file = buildDataSwc(tc.Folder, 'InitData');
            r = initMappingSpec(file);
            tc.verifyEqual(r.spec.functionCalls{1}.port, 'Rp_ReadCfg');
            tc.verifyEqual(r.spec.functionCalls{1}.interface, '/Company/Interfaces/IfReadCfg');
            tc.verifyEqual(cellfun(@(p) p.parameter, r.spec.parameters, ...
                'UniformOutput', false), {'K_Gain_C', 'K_Trim_C'});
            a = mapAutosarSwc(file, r.spec, struct('Mode', 'apply', 'Save', true, ...
                                                  'RemoveUnused', true));
            tc.verifyEqual(a.status, 'APPLIED', jsonencode(a));
        end

        function exportedFunctionPeriodIsAQuestion(tc)
            file = fullfile(tc.Folder, 'InitExp.slx');
            buildExportSwc(file, '0.01');
            r = initMappingSpec(file);
            tc.verifyNumElements(r.review, 1);
            tc.verifySubstring(r.review{1}, 'ExportedFunction:Trig');
            tc.verifyEqual(r.spec.functionCalls{1}.port, 'Pp_f');
            tc.verifyEqual({r.spec.ports{1}.block, r.spec.ports{2}.block}, {'U', 'Y'});
            a = mapAutosarSwc(file, r.spec, struct('Mode', 'apply', 'Save', true, ...
                                                  'RemoveUnused', true));
            tc.verifyEqual(a.status, 'APPLIED', jsonencode(a));
        end

        function keepWritesDownTheCurrentMapping(tc)
            file = buildSampleSwc(tc.Folder, 'InitKeep', true);
            r = initMappingSpec(file, struct('Keep', true));
            tc.verifyEqual(r.spec.ports{1}.port, 'VehSpd');
            p = mapAutosarSwc(file, r.spec);
            tc.verifyEqual(p.status, 'IN_SYNC', jsonencode(p));
        end

        function projectTemplatesAreUsed(tc)
            root = fileparts(fileparts(mfilename('fullpath')));
            rules = jsondecode(fileread(fullfile(root, 'skills', 'autosar-mapping', ...
                'rules', 'autosar_rules.json')));
            rules.draft.interfacePackage = '/Oem/If';
            rules.draft.receiverPort = 'Veh{name}_R';
            rules.draft.receiverAccessMode = 'ExplicitReceive';
            fid = fopen('rules.json', 'w');
            fprintf(fid, '%s', jsonencode(rules));
            fclose(fid);
            file = buildSampleSwc(tc.Folder, 'InitRule', true);
            r = initMappingSpec(file, struct('RulesFile', 'rules.json'));
            % The block is VehSpd: an existing prefix is not repeated.
            tc.verifyEqual(r.spec.ports{1}.port, 'VehSpd_R');
            tc.verifyEqual(r.spec.ports{1}.interface, '/Oem/If/IfSpd');
            tc.verifyEqual(r.spec.ports{1}.accessMode, 'ExplicitReceive');
            tc.verifyEqual(r.issues{1}.code, 'NAMING_RULE');
        end
    end
end

function bytes = fileBytes(file)
    fid = fopen(file);
    closeFile = onCleanup(@() fclose(fid));
    bytes = fread(fid, inf, '*uint8');
end
