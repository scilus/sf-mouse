process PREPROC_EDDY {
    input:
        val(meta)

    output:
        stdout emit: args
        path("${meta.id}__b0_bet_mask.nii.gz"), emit: mask

    script:
    """
    echo '${task.ext.extra_args}'
    touch ${meta.id}__b0_bet_mask.nii.gz
    """
}

workflow {
    PREPROC_EDDY([id: 'subject'])
    PREPROC_EDDY.out.args.view { args -> "EDDY_ARGS ${args.trim()}" }
}
