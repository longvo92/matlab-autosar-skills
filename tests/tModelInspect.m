classdef tModelInspect < matlab.unittest.TestCase
    properties
        Folder
        File
    end

    methods (TestClassSetup)
        function setup(tc)
            root = fileparts(fileparts(mfilename('fullpath')));
            tc.applyFixture(matlab.unittest.fixtures.PathFixture( ...
                fullfile(root, 'skills', 'model-inspect', 'scripts')));
            fix = tc.applyFixture(matlab.unittest.fixtures.WorkingFolderFixture);
            tc.Folder = fix.Folder;
            tc.File = buildSampleSwc(tc.Folder, 'InspSwc', true);
        end
    end

    methods (Test)
        function reportsInterfaceAndMapping(tc)
            before = fileBytes(tc.File);
            out = fullfile(tc.Folder, 'r.json');
            r = inspectModel(tc.File, struct('OutputFile', out, 'Compile', true));

            tc.verifyEqual(r.status, 'OK', jsonencode(r.sectionErrors));
            tc.verifyEqual(r.inports{1}.block, 'VehSpd');
            tc.verifyEqual(r.inports{1}.max, '300');
            tc.verifyEqual(r.compiled.ports{1}.dataType, 'uint16');
            tc.verifyEqual(r.autosar.state, 'MAPPED');
            tc.verifyEqual(numel(r.autosar.functions), 3);
            periods = sort(cellfun(@(e) e.periodSeconds, r.autosar.timingEvents));
            tc.verifyEqual(periods, [0.01 0.1], 'AbsTol', 1e-12);

            tc.verifyFalse(bdIsLoaded('InspSwc'));
            tc.verifyEqual(fileBytes(tc.File), before);
            back = jsondecode(fileread(out));
            tc.verifyEqual(back.model.name, 'InspSwc');
        end

        function keepsLoadedModelOpen(tc)
            load_system(tc.File);
            tc.addTeardown(@() close_system('InspSwc', 0));
            r = inspectModel('InspSwc');
            tc.verifyTrue(bdIsLoaded('InspSwc'));
            tc.verifyEqual(r.compiled.state, 'NOT_RUN');
            tc.verifyFalse(r.model.dirty);
        end

        function reportsBrokenCompileAsPartial(tc)
            file = buildSampleSwc(tc.Folder, 'InspBad', false);
            load_system(file);
            tc.addTeardown(@() close_system('InspBad', 0));
            set_param('InspBad/Scale', 'Gain', 'undefinedGain');
            r = inspectModel('InspBad', struct('Compile', true));
            tc.verifyEqual(r.status, 'PARTIAL');
            tc.verifyEqual(r.sectionErrors{1}.section, 'compiled');
            tc.verifyEqual(r.autosar.state, 'NOT_MAPPED');
        end

        function rejectsUnknownOption(tc)
            tc.verifyError(@() inspectModel(tc.File, struct('Compil', true)), ...
                           'inspectModel:unknownOption');
        end
    end
end

function bytes = fileBytes(file)
    fid = fopen(file);
    closeFile = onCleanup(@() fclose(fid));
    bytes = fread(fid, inf, '*uint8');
end
