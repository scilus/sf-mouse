include { NNUNET } from '../nnunet/main.nf'
include { BET } from '../bet/main.nf'

workflow BRAIN_MASK {

    take:
        ch_images           // channel: [ val(meta), dwi, bval, b0, mask ]
        method              // value: 'nnunet' or 'antspynet'

    main:

        if ( method == 'nnunet' ) {
            NNUNET(ch_images)
            ch_mask = NNUNET.out.mask
        }
        else if ( method == 'antspynet' ) {
            BET(ch_images.map { meta, dwi, bval, b0, mask -> [meta, b0] })
            ch_mask = BET.out.mask
        }
        else {
            error "Unknown brain mask method '${method}'"
        }

    emit:
        mask                = ch_mask                       // channel: [ val(meta), mask ]
}
