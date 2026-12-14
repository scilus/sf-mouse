include { MOUSE_VALIDATEMASK } from '../../modules/local/mouse/validatemask/main.nf'

workflow {
    subject_meta = [id: 'subject']
    if (params.component == 'validate') {
        MOUSE_VALIDATEMASK(Channel.of([subject_meta, file(params.reference), file(params.mask)]))
        MOUSE_VALIDATEMASK.out.mask.view { meta, mask -> "MASK ${mask}" }
    }
    else {
        error "Unknown component ${params.component}"
    }
}
