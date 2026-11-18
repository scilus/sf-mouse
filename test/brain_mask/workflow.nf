include { BRAIN_MASK } from '../../subworkflows/local/brain_mask/main.nf'

workflow {
    ch_images = Channel.of([[id: 'subject'], file('b0.nii.gz'), file('avg.nii.gz'), file('anat.nii.gz')])
    BRAIN_MASK(ch_images, params.method)
    BRAIN_MASK.out.mask.view { meta, mask -> "MASK ${meta.id} ${mask.name}" }
}
