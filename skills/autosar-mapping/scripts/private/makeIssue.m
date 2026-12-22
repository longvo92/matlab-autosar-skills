function i = makeIssue(severity, code, item, message)
%MAKEISSUE One finding with severity 'error' or 'warning'.
    i = struct('severity', severity, 'code', code, 'item', item, 'message', message);
end
