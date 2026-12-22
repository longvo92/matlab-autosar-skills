classdef tMappingSpec < matlab.unittest.TestCase
    properties
        Template
    end

    methods (TestClassSetup)
        function setup(tc)
            root = fileparts(fileparts(mfilename('fullpath')));
            skill = fullfile(root, 'skills', 'autosar-mapping');
            tc.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(skill, 'scripts')));
            tc.applyFixture(matlab.unittest.fixtures.WorkingFolderFixture);
            tc.Template = fullfile(skill, 'templates', 'mapping_template.json');
        end
    end

    methods (Test)
        function symbolDefaultsToName(tc)
            s = readMappingSpec(tc.Template);
            tc.verifyEqual(s.runnables(1).symbol, 'SpdCtrl_Init');
            tc.verifyEmpty(s.runnables(1).periodMs);
            tc.verifyEqual(s.runnables(2).periodMs, 10);
        end

        function workbookEqualsJson(tc)
            s = readMappingSpec(tc.Template);
            file = fullfile(pwd, 'spec.xlsx');
            names = {'ports', 'Ports'; 'runnables', 'Runnables'; ...
                     'dataTransfers', 'DataTransfers'};
            for k = 1:3
                items = s.(names{k, 1});
                body = squeeze(struct2cell(items(:))).';
                if isscalar(items)
                    body = reshape(struct2cell(items), 1, []);
                end
                writecell([fieldnames(items).'; body], file, 'Sheet', names{k, 2});
            end
            tc.verifyEqual(readMappingSpec(file), s);
        end

        function dataTemplatesAgree(tc)
            base = fullfile(fileparts(tc.Template), 'data_mapping_template');
            s = readMappingSpec([base '.json']);
            tc.verifyEqual(readMappingSpec([base '.xlsx']), s);
            tc.verifyEqual(s.dataStores.needsNVRAMAccess, 'true');
        end

        function rejectsBadInput(tc)
            good = struct('block', 'A', 'direction', 'in', 'port', 'Rp_A', ...
                'interface', '/P/IfA', 'element', 'A', 'accessMode', 'ImplicitReceive');
            typo = good;
            typo.acessMode = 'x';
            missing = rmfield(good, 'port');
            tc.verifyError(@() readMappingSpec(struct('ports', typo)), ...
                           'readMappingSpec:unknownField');
            tc.verifyError(@() readMappingSpec(struct('ports', missing)), ...
                           'readMappingSpec:missing');
            tc.verifyError(@() readMappingSpec(struct('ports', [])), ...
                           'readMappingSpec:empty');
            tc.verifyError(@() readMappingSpec(struct('port', good)), ...
                           'readMappingSpec:unknownSection');
        end
    end
end
