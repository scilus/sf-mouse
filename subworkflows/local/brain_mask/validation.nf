def brainMaskOption(value, String name, List allowed) {
    def option = value?.toString()
    if (!(option in allowed)) {
        throw new IllegalArgumentException("${name} must be one of ${allowed.join(', ')}, got '${value}'")
    }
    option
}

def eddyMaskMethod(value, invivo) {
    brainMaskOption(value == null ? (invivo ? 'antspynet' : 'nnunet') : value,
        'eddy_mask_method', ['nnunet', 'antspynet', 'supplied'])
}
