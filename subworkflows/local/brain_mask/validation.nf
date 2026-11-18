def brainMaskOption(value, String name, List allowed) {
    def option = value?.toString()
    if (!(option in allowed)) {
        throw new IllegalArgumentException("${name} must be one of ${allowed.join(', ')}, got '${value}'")
    }
    option
}

def brainMaskSettings(settings) {
    def method = brainMaskOption(settings.brain_mask_method, 'brain_mask_method', ['nnunet', 'anat'])
    def input = brainMaskOption(settings.brain_mask_input, 'brain_mask_input', ['dwi', 'anat'])
    if (method == 'nnunet' && input == 'anat') {
        throw new IllegalArgumentException("brain_mask_method nnunet needs the b0 and averaged DWI channels; use brain_mask_input dwi, or brain_mask_method anat")
    }
    [method: method, input: input]
}
