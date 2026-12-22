classdef tGeneratedData < matlab.unittest.TestCase
    % Calibration, measurement, data store, call and code mapping must reach the
    % generated C code and ARXML.
    methods (Test)
        function namesReachCodeAndArxml(tc)
            root = fileparts(fileparts(mfilename('fullpath')));
            tc.applyFixture(matlab.unittest.fixtures.PathFixture( ...
                fullfile(root, 'skills', 'autosar-mapping', 'scripts')));
            fix = tc.applyFixture(matlab.unittest.fixtures.WorkingFolderFixture);
            tc.addTeardown(@() bdclose('all'));
            file = buildDataSwc(fix.Folder, 'GenData');
            r = mapAutosarSwc(file, dataSpec(), struct('Mode', 'apply', ...
                'Save', true, 'RemoveUnused', true));
            tc.assertEqual(r.status, 'APPLIED', jsonencode(r));

            load_system(file);
            set_param('GenData', 'GenCodeOnly', 'on');
            slbuild('GenData');
            build = fullfile(fix.Folder, 'GenData_autosar_rtw');
            code = fileread(fullfile(build, 'GenData.c'));
            for text = {'Rte_CData_K_Gain_C', 'Rte_Prm_Rp_Cal_Trim', 'Gain_MP', ...
                        'Hold_MP', 'Rte_Pim_PimOdo', 'Rte_Call_Rp_Cfg_Read', ...
                        'Data_10ms', 'CODE_FAST'}
                tc.verifySubstring(code, text{1});
            end
            files = dir(fullfile(build, '**', '*.arxml'));
            xml = '';
            for k = 1:numel(files)
                xml = [xml fileread(fullfile(files(k).folder, files(k).name))]; %#ok<AGROW>
            end
            for name = {'K_Gain_C', 'Rp_Cal', 'IfCal', 'Gain_MP', 'Hold_MP', ...
                        'PimOdo', 'Rp_Cfg', 'Read', 'CODE_FAST', 'CALIB'}
                tc.verifySubstring(xml, ['<SHORT-NAME>' name{1} '</SHORT-NAME>']);
            end
            tc.verifySubstring(xml, 'READ-WRITE');
        end
    end
end
