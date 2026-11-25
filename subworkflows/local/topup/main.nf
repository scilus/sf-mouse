include { PREPROC_VALIDATEREVERSE } from '../../../modules/local/preproc/validatereverse/main.nf'
include { PREPROC_TOPUP } from '../../../modules/nf-neuro/preproc/topup/main.nf'
include { PREPROC_EDDY } from '../../../modules/nf-neuro/preproc/eddy/main.nf'
include { PREPROC_APPLYTOPUP } from '../../../modules/local/preproc/applytopup/main.nf'
include { PREPROC_EXTRACTFORWARDB0 } from '../../../modules/local/preproc/extractforwardb0/main.nf'
include { BRAIN_MASK as EDDY_BRAIN_MASK } from '../brain_mask/main.nf'
include { eddyMaskMethod } from '../brain_mask/validation.nf'
include { MOUSE_VALIDATEMASK as VALIDATE_EDDY_MASK } from '../../../modules/local/mouse/validatemask/main.nf'
include { prepareTopupInputs } from './metadata.nf'

workflow TOPUP_EDDY {
    take:
    original_dwi
    processed_dwi
    validator
    input_masks

    main:
    mask_method = eddyMaskMethod(params.eddy_mask_method, params.invivo)
    ch_reverse = original_dwi.map { meta, dwi, bval, bvec ->
        prepareTopupInputs(meta, dwi, params, log)
    }
    PREPROC_VALIDATEREVERSE(ch_reverse, validator)
    ch_topup_inputs = processed_dwi.join(PREPROC_VALIDATEREVERSE.out.validated, failOnMismatch: true, failOnDuplicate: true)
        .map { meta, dwi, bval, bvec, reverse, rev_bval, rev_bvec, direction, readout ->
            [meta + [dir: direction, readout: readout], dwi, bval, bvec, reverse, rev_bval, rev_bval ? rev_bvec : []]
        }
    config_file = params.topup_config_file ? file(params.topup_config_file, checkIfExists: true) : []
    if (config_file && !java.nio.file.Files.isRegularFile(config_file)) {
        error "topup_config_file must be a regular file: ${params.topup_config_file}"
    }
    PREPROC_TOPUP(
        ch_topup_inputs.map { meta, dwi, bval, bvec, reverse, rev_bval, rev_bvec ->
            [meta, dwi, bval, bvec, [], rev_bval ? reverse : [], rev_bval, rev_bvec, rev_bval ? [] : reverse]
        },
        [params.topup_config, config_file]
    )
    ch_eddy_inputs = ch_topup_inputs
        .map { meta, dwi, bval, bvec, reverse, rev_bval, rev_bvec -> [meta, dwi, bval, bvec] }
        .join(PREPROC_TOPUP.out.topup_corrected_b0s, failOnMismatch: true, failOnDuplicate: true)
        .join(PREPROC_TOPUP.out.topup_fieldcoef, failOnMismatch: true, failOnDuplicate: true)
        .join(PREPROC_TOPUP.out.topup_movpart, failOnMismatch: true, failOnDuplicate: true)

    if (mask_method == 'supplied') {
        ch_eddy_masks = ch_eddy_inputs
            .map { meta, _dwi, _bval, _bvec, _b0s, _fieldcoef, _movpart -> [[id: meta.id], meta] }
            .join(input_masks, remainder: true, failOnDuplicate: true)
            .filter { _key, meta, _mask -> meta != null }
            .map { _key, meta, mask ->
                if (!mask) error "${meta.id}: eddy_mask_method supplied requires an input mask"
                [meta, mask]
            }
    }
    else {
        PREPROC_EXTRACTFORWARDB0(PREPROC_TOPUP.out.topup_corrected_b0s)
        ch_forward_b0 = PREPROC_EXTRACTFORWARDB0.out.b0
        if (mask_method == 'nnunet') {
            PREPROC_APPLYTOPUP(ch_eddy_inputs.map { meta, dwi, _bval, _bvec, _b0s, fieldcoef, movpart ->
                [meta, dwi, fieldcoef, movpart]
            })
            ch_mask_images = PREPROC_APPLYTOPUP.out.corrected
                .join(ch_eddy_inputs.map { meta, _dwi, bval, _bvec, _b0s, _fieldcoef, _movpart -> [meta, bval] },
                    failOnMismatch: true, failOnDuplicate: true)
                .join(ch_forward_b0, failOnMismatch: true, failOnDuplicate: true)
                .map { meta, dwi, bval, b0 -> [meta, dwi, bval, b0, []] }
        }
        else {
            ch_mask_images = ch_forward_b0.map { meta, b0 -> [meta, b0, [], b0, []] }
        }
        EDDY_BRAIN_MASK(ch_mask_images, mask_method)
        ch_eddy_masks = EDDY_BRAIN_MASK.out.mask
    }
    VALIDATE_EDDY_MASK(ch_eddy_inputs
        .map { meta, dwi, _bval, _bvec, _b0s, _fieldcoef, _movpart -> [meta, dwi] }
        .join(ch_eddy_masks, failOnMismatch: true, failOnDuplicate: true))
    ch_eddy = ch_eddy_inputs
        .join(VALIDATE_EDDY_MASK.out.mask, failOnMismatch: true, failOnDuplicate: true)
        .map { meta, dwi, bval, bvec, corrected_b0s, fieldcoef, movpart, mask ->
            [meta, dwi, bval, bvec, [], [], [], corrected_b0s, fieldcoef, movpart, mask]
        }
    PREPROC_EDDY(ch_eddy)
    ch_corrected = PREPROC_EDDY.out.dwi_corrected
        .join(PREPROC_EDDY.out.bval_corrected, failOnMismatch: true, failOnDuplicate: true)
        .join(PREPROC_EDDY.out.bvec_corrected, failOnMismatch: true, failOnDuplicate: true)
        .map { meta, dwi, bval, bvec -> [[id: meta.id], dwi, bval, bvec] }
    ch_qc = PREPROC_TOPUP.out.mqc.map { meta, qc -> [[id: meta.id], qc] }
        .mix(
            PREPROC_EDDY.out.dwi_eddy_mqc.map { meta, qc -> [[id: meta.id], qc] },
            PREPROC_EDDY.out.dwi_eddy_volumes_mqc.map { meta, qc -> [[id: meta.id], qc] },
            PREPROC_EDDY.out.eddy_fd_mqc.map { meta, qc -> [[id: meta.id], qc] }
        )

    emit:
    dwi = ch_corrected
    qc = ch_qc
    reverse_b0_mean = PREPROC_TOPUP.out.rev_b0_mean.map { meta, image -> [[id: meta.id], image] }
    eddy_mask = PREPROC_EDDY.out.b0_mask.map { meta, mask -> [[id: meta.id], mask] }
}
