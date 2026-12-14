include { PREPROC_APPLYTOPUP } from '../../modules/local/preproc/applytopup/main.nf'

workflow {
    ch_input = Channel.of([[id: 'subject', dir: params.direction, readout: 0.0147], file('image.nii.gz'), file('fieldcoef.nii.gz'), file('movpar.txt')])
    PREPROC_APPLYTOPUP(ch_input)
    PREPROC_APPLYTOPUP.out.corrected.view { meta, image -> "CORRECTED ${meta.id} ${image.name}" }
}
