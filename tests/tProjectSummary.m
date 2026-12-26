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
            tc.Out = fullfile(tc.Root, 'docs', 'model-summary.md');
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
            tc.verifyEqual(spd.description, ...
                'Closed-loop vehicle speed controller.');
            tc.verifyEqual(states(s), {'NEW'});
            back = jsondecode(fileread(json));
            tc.verifyEqual(numel(back.models), 4);
        end

        function tracksChangesThroughDependencies(tc)
            tc.writeSummary();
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

        function acceptsGoodSummary(tc)
            tc.writeSummary();
            load_system(fullfile(tc.Root, 'models', 'SpdCtl.slx'));
            r = checkSummary(tc.Root);
            tc.verifyEqual(r.status, 'PASS', jsonencode(r.issues));
            tc.verifyTrue(bdIsLoaded('SpdCtl'));
            tc.verifyFalse(bdIsLoaded('VehTop'));
            tc.verifyFalse(bdIsLoaded('ModeMgr'));
        end

        function rejectsBadSummary(tc)
            r = checkSummary(tc.Root);
            tc.verifyEqual(unique(codes(r)), {'NO_ENTRY', 'NO_FILE'});

            tc.writeSummary();
            tc.editSummary('`SpdCtl:1`', '`SpdCtl:1` `SpdCtl:999`');
            tc.editSummary('`ModeMgr:1`', '`ModeMgr:1` {{port}}');
            tc.editSummary('`VehTop:1`', '`SpdCtl:1`');
            text = fileread(tc.Out);
            spd = pick(scanProject(tc.Root), 'SpdCtl');
            writeFile(tc.Out, [text, entryText(spd), ...
                strrep(entryText(spd), spd.file, 'models/Gone.slx')]);
            r = checkSummary(tc.Root);
            tc.verifyEqual(sort(codes(r)), sort({'BAD_SID', 'PLACEHOLDER', ...
                'NO_CITATION', 'DUPLICATE_ENTRY', 'ORPHAN'}), ...
                jsonencode(r.issues));

            tc.changeLibrary();
            r = checkSummary(tc.Root);
            tc.verifyEqual(nnz(strcmp(codes(r), 'OUTDATED')), 3);
        end

        function entryEndsAtNextHeading(tc)
            tc.writeSummary();
            tc.editSummary('See `VehTop:1`.', ...
                sprintf('Text.\n\n## Open points\n\n- `VehTop:1`'));
            r = checkSummary(tc.Root);
            tc.verifyEqual(codes(r), {'NO_CITATION'}, jsonencode(r.issues));
        end

        function readsCustomFileWithCrLf(tc)
            tc.writeSummary();
            file = fullfile(tc.Root, 'MODELS.md');
            writeFile(file, strrep(fileread(tc.Out), newline, sprintf('\r\n')));
            delete(tc.Out);
            r = checkSummary(tc.Root, struct('SummaryFile', file));
            tc.verifyEqual(r.status, 'PASS', jsonencode(r.issues));
        end

        function templateMatchesTheParser(tc)
            repo = fileparts(fileparts(mfilename('fullpath')));
            text = fileread(fullfile(repo, 'skills', 'project-summary', ...
                'templates', 'summary.md'));
            spd = pick(scanProject(tc.Root), 'SpdCtl');
            for key = {'file', 'source', 'fingerprint'}
                text = strrep(text, ['{{' key{1} '}}'], spd.(key{1}));
            end
            mkdir(fileparts(tc.Out));
            writeFile(tc.Out, text);
            tc.verifyEqual(pick(scanProject(tc.Root), 'SpdCtl').state, ...
                'UNCHANGED');
        end
    end

    methods
        function writeSummary(tc)
            s = scanProject(tc.Root);
            parts = cellfun(@entryText, s.models, 'UniformOutput', false);
            mkdir(fileparts(tc.Out));
            writeFile(tc.Out, ['# Sample' newline parts{:}]);
        end

        function editSummary(tc, old, new)
            text = fileread(tc.Out);
            tc.assertSubstring(text, old);
            writeFile(tc.Out, strrep(text, old, new));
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

function text = entryText(m)
    text = sprintf(['\n### %s\n<!-- model file="%s" source="%s" ' ...
        'fingerprint="%s" -->\n\nSee `%s:1`.\n'], ...
        m.name, m.file, m.source, m.fingerprint, m.name);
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
