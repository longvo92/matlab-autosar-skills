classdef tProjectSummary < matlab.unittest.TestCase
    properties
        Root
        Out
    end

    methods (TestMethodSetup)
        function setup(tc)
            repo = fileparts(fileparts(mfilename('fullpath')));
            tc.applyFixture(matlab.unittest.fixtures.PathFixture( ...
                fullfile(repo, 'skills', 'project-summary', 'scripts')));
            fix = tc.applyFixture(matlab.unittest.fixtures.WorkingFolderFixture);
            [~, info] = fileattrib(fix.Folder);
            tc.Root = buildSampleProject(info.Name);
            tc.applyFixture(matlab.unittest.fixtures.PathFixture( ...
                {fullfile(tc.Root, 'models'), fullfile(tc.Root, 'lib')}));
            tc.Out = fullfile(tc.Root, 'docs', 'model-summary');
            tc.addTeardown(@() bdclose('all'));
        end
    end

    methods (Test)
        function scansWithoutLoading(tc)
            before = numel(Simulink.allBlockDiagrams());
            json = fullfile(tc.Root, 'scan.json');
            s = scanProject(tc.Root, struct('OutputFile', json));

            tc.verifyEqual(s.status, 'OK');
            tc.verifyEqual(numel(Simulink.allBlockDiagrams()), before);
            names = modelNames(s);
            tc.verifyEqual(sort(names), {'CtlLib', 'ModeMgr', 'SpdCtl', 'VehTop'});
            tc.verifyEqual(names{end}, 'VehTop');
            tc.verifyLessThan(find(strcmp(names, 'CtlLib')), ...
                find(strcmp(names, 'ModeMgr')));

            mode = pick(s, 'ModeMgr');
            tc.verifyEqual(mode.usedBy, {'VehTop'});
            tc.verifyEqual(mode.uses{1}.type, 'library');
            tc.verifyEqual(mode.uses{1}.location, 'PROJECT');
            tc.verifyEqual(mode.uses{1}.file, 'lib/CtlLib.slx');
            spd = pick(s, 'SpdCtl');
            tc.verifyEqual(spd.inports, {'SpdRef', 'SpdAct'});
            tc.verifyEqual(spd.names, {'KiSpd_C', 'KpSpd_C', 'SpdErr_MP'});
            tc.verifyEmpty(mode.names);
            custom = scanProject(tc.Root, struct('NamePattern', 'Kp\w+'));
            tc.verifyEqual(pick(custom, 'SpdCtl').names, {'KpSpd_C'});
            tc.verifyEqual(spd.description, ...
                'Closed-loop vehicle speed controller.');
            tc.verifyEqual(states(s), {'NEW'});
            back = jsondecode(fileread(json));
            tc.verifyEqual(numel(back.models), 4);
        end

        function tracksChangesThroughDependencies(tc)
            tc.writeSummaries();
            tc.verifyEqual(states(scanProject(tc.Root)), {'UNCHANGED'});

            tc.changeLibrary();
            s = scanProject(tc.Root);
            tc.verifyEqual(pick(s, 'CtlLib').state, 'CHANGED');
            tc.verifyEqual(pick(s, 'ModeMgr').state, 'DEPENDENCY_CHANGED');
            tc.verifyEqual(pick(s, 'VehTop').state, 'DEPENDENCY_CHANGED');
            tc.verifyEqual(pick(s, 'SpdCtl').state, 'UNCHANGED');
        end

        function readsLinksInsideLibraries(tc)
            load_system(fullfile(tc.Root, 'lib', 'CtlLib.slx'));
            new_system('OutLib', 'Library');
            add_block('CtlLib/TqLimit', 'OutLib/Wrap');
            save_system('OutLib', fullfile(tc.Root, 'lib', 'OutLib.slx'));
            save_system('OutLib', fullfile(tc.Root, 'lib', 'OldLib.mdl'));
            bdclose('all');
            s = scanProject(tc.Root);
            use = pick(s, 'OutLib').uses{1};
            tc.verifyEqual({use.type, use.reference, use.sid, use.location}, ...
                {'library', 'CtlLib/TqLimit', 'OutLib:1', 'PROJECT'});
            tc.verifyFalse(pick(s, 'OldLib').usesKnown);

            before = pick(s, 'OutLib').fingerprint;
            tc.changeLibrary();
            tc.verifyNotEqual( ...
                pick(scanProject(tc.Root), 'OutLib').fingerprint, before);
        end

        function reportsBrokenAndMissing(tc)
            writeFile(fullfile(tc.Root, 'models', 'Bad.slx'), 'not a model');
            delete(fullfile(tc.Root, 'lib', 'CtlLib.slx'));
            mkdir(fullfile(tc.Root, 'slprj'));
            copyfile(fullfile(tc.Root, 'models', 'SpdCtl.slx'), ...
                fullfile(tc.Root, 'slprj', 'Cached.slx'));
            s = scanProject(tc.Root);
            tc.verifyEqual(s.status, 'PARTIAL');
            tc.verifyEqual(pick(s, 'Bad').state, 'UNREADABLE');
            tc.verifyEqual(pick(s, 'ModeMgr').uses{1}.location, 'MISSING');
            tc.verifyFalse(any(strcmp(modelNames(s), 'Cached')));
            r = checkSummary(tc.Root);
            tc.verifyTrue(any(strcmp(codes(r), 'UNREADABLE')));
        end

        function reportsSessionAndDuplicates(tc)
            load_system(fullfile(tc.Root, 'models', 'SpdCtl.slx'));
            set_param('SpdCtl', 'Description', 'edited');
            mkdir(fullfile(tc.Root, 'old'));
            copyfile(fullfile(tc.Root, 'models', 'SpdCtl.slx'), ...
                fullfile(tc.Root, 'old', 'SpdCtl.slx'));
            s = scanProject(tc.Root);
            hits = s.models(strcmp(modelNames(s), 'SpdCtl'));
            tc.verifyEqual(cellfun(@(m) m.duplicateName, hits), [true true]);
            tc.verifyEqual(sort(cellfun(@(m) m.session, hits, ...
                'UniformOutput', false)), {'OTHER_FILE', 'UNSAVED'});
        end

        function acceptsGoodSummaries(tc)
            tc.writeSummaries();
            load_system(fullfile(tc.Root, 'models', 'SpdCtl.slx'));
            r = checkSummary(tc.Root);
            tc.verifyEqual(r.status, 'PASS', jsonencode(r.issues));
            tc.verifyTrue(bdIsLoaded('SpdCtl'));
            tc.verifyFalse(bdIsLoaded('VehTop'));
            tc.verifyFalse(bdIsLoaded('ModeMgr'));
        end

        function rejectsBadSummaries(tc)
            r = checkSummary(tc.Root);
            tc.verifyEqual(unique(codes(r)), {'NO_OVERVIEW', 'NO_SUMMARY'});

            tc.writeSummaries();
            tc.editSummary('models/SpdCtl.slx.md', '`SpdCtl:1`', '`SpdCtl:999`');
            tc.editSummary('models/SpdCtl.slx.md', '`KiSpd_C`', '');
            tc.editSummary('models/ModeMgr.slx.md', '`BrkPed`', '{{port}}');
            tc.editSummary('models/VehTop.slx.md', '`VehTop:1`', 'none');
            tc.editSummary('README.md', '(lib/CtlLib.slx.md)', '');
            copyfile(fullfile(tc.Out, 'models', 'SpdCtl.slx.md'), ...
                fullfile(tc.Out, 'SpdCtl.slx.md'));
            r = checkSummary(tc.Root);
            tc.verifyEqual(sort(codes(r)), sort({'BAD_SID', 'PLACEHOLDER', ...
                'PORT_NOT_COVERED', 'NAME_NOT_COVERED', 'NO_CITATION', 'NOT_IN_OVERVIEW', ...
                'ORPHAN'}), jsonencode(r.issues));

            tc.changeLibrary();
            r = checkSummary(tc.Root);
            tc.verifyEqual(nnz(strcmp(codes(r), 'OUTDATED')), 3);
        end
    end

    methods
        function writeSummaries(tc)
            s = scanProject(tc.Root);
            links = '';
            for k = 1:numel(s.models)
                m = s.models{k};
                ports = strjoin(strcat('`', [m.inports, m.outports, m.names], '`'), ' ');
                file = fullfile(tc.Out, m.summary);
                if ~isfolder(fileparts(file))
                    mkdir(fileparts(file));
                end
                writeFile(file, sprintf(['---\nmodel: %s\nfile: %s\n' ...
                    'source: %s\nfingerprint: %s\n---\n\nSee `%s:1`. %s\n'], ...
                    m.name, m.file, m.source, m.fingerprint, m.name, ports));
                links = sprintf('%s- [%s](%s)\n', links, m.name, m.summary);
            end
            writeFile(fullfile(tc.Out, 'README.md'), links);
        end

        function editSummary(tc, name, old, new)
            file = fullfile(tc.Out, name);
            text = fileread(file);
            tc.assertSubstring(text, old);
            writeFile(file, strrep(text, old, new));
        end

        function changeLibrary(tc)
            load_system(fullfile(tc.Root, 'lib', 'CtlLib.slx'));
            set_param('CtlLib', 'Lock', 'off');
            set_param('CtlLib/TqLimit/Limit', 'UpperLimit', '300');
            save_system('CtlLib');
            close_system('CtlLib', 0);
        end
    end
end

function writeFile(file, text)
    fid = fopen(file, 'w', 'n', 'UTF-8');
    fprintf(fid, '%s', text);
    fclose(fid);
end

function names = modelNames(s)
    names = cellfun(@(m) m.name, s.models, 'UniformOutput', false);
end

function m = pick(s, name)
    m = s.models{strcmp(modelNames(s), name)};
end

function list = states(s)
    list = unique(cellfun(@(m) m.state, s.models, 'UniformOutput', false));
end

function list = codes(r)
    list = cellfun(@(i) i.code, r.issues, 'UniformOutput', false);
end
