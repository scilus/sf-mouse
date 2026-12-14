def parseBoolean(value, String name) {
    if (value instanceof Boolean) {
        return value
    }
    if (value instanceof String && value.toLowerCase() in ['true', 'false']) {
        return value.toBoolean()
    }
    throw new IllegalArgumentException("${name} must be true or false, got '${value}'")
}

def brainMaskOption(value, String name, List allowed) {
    def option = value?.toString()
    if (!(option in allowed)) {
        throw new IllegalArgumentException("${name} must be one of ${allowed.join(', ')}, got '${value}'")
    }
    option
}

def eddyMaskMethod(value, invivo) {
    def isInvivo = parseBoolean(invivo, 'invivo')
    brainMaskOption(value == null ? (isInvivo ? 'antspynet' : 'nnunet') : value,
        'eddy_mask_method', ['nnunet', 'antspynet', 'supplied'])
}
