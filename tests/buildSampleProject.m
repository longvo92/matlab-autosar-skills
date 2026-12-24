function root = buildSampleProject(root)
%BUILDSAMPLEPROJECT Create a small multi-model project for the summary tests.
%   ROOT = BUILDSAMPLEPROJECT(ROOT) writes these files into the folder ROOT:
%     models/VehTop.slx     references SpdCtl and ModeMgr
%     models/SpdCtl.slx     PI controller, *_C calibrations, *_MP signal
%     models/ModeMgr.slx    MATLAB Function block and a library link
%     lib/CtlLib.slx        library with one limiter
%
%   Requires Simulink.

    models = fullfile(root, 'models');
    lib = fullfile(root, 'lib');
    mkdir(models);
    mkdir(lib);
    oldPath = addpath(models, lib);
    restorePath = onCleanup(@() path(oldPath));

    buildLibrary(lib);
    buildSpeedControl(models);
    buildModeManager(models);
    buildTop(models);
    close_system('CtlLib', 0);
end

function buildLibrary(folder)
    new_system('CtlLib', 'Library');
    add_block('built-in/Subsystem', 'CtlLib/TqLimit', ...
        'Position', [100 40 200 100]);
    add_block('built-in/Inport', 'CtlLib/TqLimit/In', ...
        'Position', [30 40 60 54]);
    add_block('built-in/Saturate', 'CtlLib/TqLimit/Limit', ...
        'UpperLimit', '250', 'LowerLimit', '-50', 'Position', [100 30 140 64]);
    add_block('built-in/Outport', 'CtlLib/TqLimit/Out', ...
        'Position', [180 40 210 54]);
    add_line('CtlLib/TqLimit', {'In/1', 'Limit/1'}, {'Limit/1', 'Out/1'});
    save_system('CtlLib', fullfile(folder, 'CtlLib.slx'));
end

function buildSpeedControl(folder)
    m = newModel('SpdCtl', 'Closed-loop vehicle speed controller.');
    add_block('built-in/Inport', [m '/SpdRef'], 'Position', [30 40 60 54]);
    add_block('built-in/Inport', [m '/SpdAct'], 'Position', [30 100 60 114]);
    add_block('built-in/Subsystem', [m '/PI'], 'Position', [120 40 220 120]);
    add_block('built-in/Outport', [m '/TqReq'], 'Position', [300 70 330 84]);

    s = [m '/PI'];
    add_block('built-in/Inport', [s '/Ref'], 'Position', [30 40 60 54]);
    add_block('built-in/Inport', [s '/Act'], 'Position', [30 100 60 114]);
    add_block('built-in/Sum', [s '/Err'], 'Inputs', '+-', ...
        'Position', [100 50 130 100]);
    add_block('built-in/Gain', [s '/P'], 'Gain', 'KpSpd_C', ...
        'Position', [180 30 220 60]);
    add_block('built-in/DiscreteIntegrator', [s '/I'], ...
        'gainval', 'KiSpd_C', 'SampleTime', '0.01', ...
        'Position', [180 90 220 130]);
    add_block('built-in/Sum', [s '/Add'], 'Inputs', '++', ...
        'Position', [270 50 300 100]);
    add_block('built-in/Outport', [s '/Tq'], 'Position', [350 70 380 84]);
    add_line(s, {'Ref/1', 'Act/1', 'Err/1', 'P/1', 'I/1', 'Add/1'}, ...
        {'Err/1', 'Err/2', 'P/1', 'Add/1', 'Add/2', 'Tq/1'});
    errLine = add_line(s, 'Err/1', 'I/1');
    set_param(errLine, 'Name', 'SpdErr_MP');
    add_line(m, {'SpdRef/1', 'SpdAct/1', 'PI/1'}, {'PI/1', 'PI/2', 'TqReq/1'});

    ws = get_param(m, 'ModelWorkspace');
    assignin(ws, 'KpSpd_C', 12.5);
    assignin(ws, 'KiSpd_C', 0.8);
    saveModel(m, folder);
end

function buildModeManager(folder)
    m = newModel('ModeMgr', '');
    add_block('built-in/Inport', [m '/TqReq'], 'Position', [30 40 60 54]);
    add_block('built-in/Inport', [m '/BrkPed'], 'Position', [30 100 60 114]);
    add_block('simulink/User-Defined Functions/MATLAB Function', ...
        [m '/BrakeCut'], 'Position', [120 40 220 120]);
    chart = find(slroot, '-isa', 'Stateflow.EMChart', ...
        'Path', [m '/BrakeCut']);
    chart.Script = sprintf(['function tq = BrakeCut(tqReq, brk)\n' ...
        '%% Torque request is cut while the brake pedal is pressed.\n' ...
        'if brk > 0.05\n    tq = 0;\nelse\n    tq = tqReq;\nend\n']);
    add_block('CtlLib/TqLimit', [m '/TqLimit'], 'Position', [270 50 350 110]);
    add_block('built-in/Outport', [m '/TqCmd'], 'Position', [400 70 430 84]);
    add_line(m, {'TqReq/1', 'BrkPed/1', 'BrakeCut/1', 'TqLimit/1'}, ...
        {'BrakeCut/1', 'BrakeCut/2', 'TqLimit/1', 'TqCmd/1'});
    saveModel(m, folder);
end

function buildTop(folder)
    m = newModel('VehTop', '');
    names = {'SpdRef', 'SpdAct', 'BrkPed'};
    for k = 1:3
        add_block('built-in/Inport', [m '/' names{k}], ...
            'Position', [30 40*k 60 40*k+14]);
    end
    add_block('built-in/ModelReference', [m '/SpdCtl'], ...
        'ModelName', 'SpdCtl', 'Position', [120 30 220 110]);
    add_block('built-in/ModelReference', [m '/ModeMgr'], ...
        'ModelName', 'ModeMgr', 'Position', [280 50 380 130]);
    add_block('built-in/Outport', [m '/TqCmd'], 'Position', [440 80 470 94]);
    add_line(m, {'SpdRef/1', 'SpdAct/1', 'SpdCtl/1', 'BrkPed/1', 'ModeMgr/1'}, ...
        {'SpdCtl/1', 'SpdCtl/2', 'ModeMgr/1', 'ModeMgr/2', 'TqCmd/1'});
    saveModel(m, folder);
    close_system('ModeMgr', 0);
    close_system('SpdCtl', 0);
end

function m = newModel(m, description)
    new_system(m);
    set_param(m, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', ...
        'FixedStep', '0.01', 'Description', description);
end

function saveModel(m, folder)
    save_system(m, fullfile(folder, [m '.slx']));
    close_system(m, 0);
end
