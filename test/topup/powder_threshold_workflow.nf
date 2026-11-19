include { IMAGE_POWDERAVERAGE } from '../../modules/nf-neuro/image/powderaverage/main.nf'

workflow NNUNET {
    take:
    images
    main:
    IMAGE_POWDERAVERAGE(images)
    emit:
    average = IMAGE_POWDERAVERAGE.out.pwd_avg
}

workflow EDDY_BRAIN_MASK {
    take:
    images
    main:
    NNUNET(images)
    emit:
    average = NNUNET.out.average
}

workflow TOPUP_EDDY {
    take:
    images
    main:
    EDDY_BRAIN_MASK(images)
    emit:
    average = EDDY_BRAIN_MASK.out.average
}

workflow {
    dwi = file(params.dwi)
    bval = file(params.bval)
    TOPUP_EDDY(Channel.of([[id: 'eddy'], dwi, bval, []]))
    NNUNET(Channel.of([[id: 'downstream'], dwi, bval, []]))
    TOPUP_EDDY.out.average.view { meta, average -> "AVERAGE ${meta.id} ${average}" }
    NNUNET.out.average.view { meta, average -> "AVERAGE ${meta.id} ${average}" }
}
