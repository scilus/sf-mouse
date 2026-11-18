include { NNUNET } from '../nnunet/main.nf'
include { BET } from '../bet/main.nf'

workflow BRAIN_MASK {

    take:
        ch_images           // channel: [ val(meta), b0, avg_dwi, anat ]
        method              // value: 'nnunet' or 'anat'

    main:

        if ( method == 'nnunet' ) {
            NNUNET(ch_images.map { meta, b0, avg_dwi, anat -> [meta, avg_dwi, b0] })
            ch_mask = NNUNET.out.mask
        }
        else if ( method == 'anat' ) {
            BET(ch_images.map { meta, b0, avg_dwi, anat -> [meta, anat] })
            ch_mask = BET.out.mask
        }
        else {
            error "Unknown brain mask method '${method}'"
        }

    emit:
        mask                = ch_mask                       // channel: [ val(meta), mask ]
}
