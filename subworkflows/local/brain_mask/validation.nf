def brainMaskOption(value, String name, List allowed) {
    def option = value?.toString()
    if (!(option in allowed)) {
        throw new IllegalArgumentException("${name} must be one of ${allowed.join(', ')}, got '${value}'")
    }
    option
}
