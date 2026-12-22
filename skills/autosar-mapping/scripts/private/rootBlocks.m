function names = rootBlocks(name, blockType)
%ROOTBLOCKS Names of the root data ports; function-call triggers carry no data.
    blocks = find_system(name, 'SearchDepth', 1, 'BlockType', blockType);
    if strcmp(blockType, 'Inport')  % function-call triggers carry no data
        blocks = blocks(strcmp(get_param(blocks, 'OutputFunctionCall'), 'off'));
    end
    names = reshape(cellfun(@(b) get_param(b, 'Name'), blocks, ...
                            'UniformOutput', false), 1, []);
end
