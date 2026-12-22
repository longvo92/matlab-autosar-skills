function runSkillTests(varargin)
%RUNSKILLTESTS Run all tests, or the named test classes; error on failure.
%   matlab -batch "addpath('tests'); runSkillTests"
%   matlab -batch "addpath('tests'); runSkillTests('tMappingSpec')"
    here = fileparts(mfilename('fullpath'));
    addpath(here);
    if nargin == 0
        suite = matlab.unittest.TestSuite.fromFolder(here);
    else
        parts = cellfun(@(c) matlab.unittest.TestSuite.fromFile( ...
            fullfile(here, [c '.m'])), varargin, 'UniformOutput', false);
        suite = [parts{:}];
    end
    results = run(matlab.unittest.TestRunner.withTextOutput, suite);
    disp(table(results));
    if isempty(results) || any(~[results.Passed])
        error('runSkillTests:failed', '%d of %d tests did not pass.', ...
              sum(~[results.Passed]), numel(results));
    end
end
