classdef tGeneratedArtifacts < matlab.unittest.TestCase
    % The applied mapping must reach the generated C code and ARXML.
    methods (Test)
        function namesReachCodeAndArxml(tc)
            root = fileparts(fileparts(mfilename('fullpath')));
            skill = fullfile(root, 'skills', 'autosar-mapping');
            tc.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(skill, 'scripts')));
            fix = tc.applyFixture(matlab.unittest.fixtures.WorkingFolderFixture);
            tc.addTeardown(@() bdclose('all'));
            file = buildSampleSwc(fix.Folder, 'GenSwc', true);
            r = mapAutosarSwc(file, fullfile(skill, 'templates', 'mapping_template.json'), ...
                struct('Mode', 'apply', 'Save', true, 'RemoveUnused', true));
            tc.assertEqual(r.status, 'APPLIED', jsonencode(r));

            load_system(file);
            set_param('GenSwc', 'GenCodeOnly', 'on');
            slbuild('GenSwc');
            code = fileread(fullfile(fix.Folder, 'GenSwc_autosar_rtw', 'GenSwc.c'));
            tc.verifySubstring(code, 'SpdCtrl_10ms');
            tc.verifySubstring(code, 'SpdCtrl_100ms');
            tc.verifySubstring(code, 'Rp_VehSpd_VehSpd');
            tc.verifySubstring(code, 'Pp_SpdOut_SpdOut');
            tc.verifySubstring(code, 'Irv_Spd');
            files = dir(fullfile(fix.Folder, 'GenSwc_autosar_rtw', '**', '*.arxml'));
            tc.assertNotEmpty(files);
            xml = '';
            for k = 1:numel(files)
                xml = [xml fileread(fullfile(files(k).folder, files(k).name))]; %#ok<AGROW>
            end
            tc.verifySubstring(xml, '<SHORT-NAME>Rp_VehSpd</SHORT-NAME>');
            tc.verifySubstring(xml, '<SHORT-NAME>IfVehSpd</SHORT-NAME>');
            tc.verifySubstring(xml, '<SHORT-NAME>SpdCtrl_10ms</SHORT-NAME>');
        end
    end
end
