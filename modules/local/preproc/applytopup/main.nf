process PREPROC_APPLYTOPUP {
    tag "$meta.id"
    label 'process_single'

    container "scilus/scilus:2.2.2"

    input:
        tuple val(meta), path(image), path(fieldcoef), path(movpar)

    output:
        tuple val(meta), path("*__topup_corrected.nii.gz"), emit: corrected
        path "versions.yml"                               , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    def prefix_topup = task.ext.prefix_topup ?: "topup_results"
    def args = task.ext.args ?: ""
    def axes = [x: "1 0 0", y: "0 1 0", z: "0 0 1"]
    def axis = axes[meta.dir]
    if ( !axis ) error "${meta.id}: meta.dir must be x, y or z to apply topup, got '${meta.dir}'"
    if ( !meta.readout ) error "${meta.id}: meta.readout is required to apply topup"
    def readout = String.format(Locale.ROOT, "%.4f", meta.readout as double)
    def reverse = axis.replace("1", "-1")

    // acqparams.txt row 1 is the forward acquisition, row 2 the reverse, as written for topup
    """
    printf "${axis} ${readout}\\n${reverse} ${readout}\\n" > acqparams.txt

    applytopup --imain=$image --datain=acqparams.txt --inindex=1 \\
        --topup=${prefix_topup} --method=jac \\
        --out=${prefix}__topup_corrected $args

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        fsl: \$(flirt -version 2>&1 | sed -E 's/.*version ([0-9.]+).*/\\1/')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"

    """
    touch ${prefix}__topup_corrected.nii.gz

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        fsl: \$(flirt -version 2>&1 | sed -E 's/.*version ([0-9.]+).*/\\1/')
    END_VERSIONS
    """
}
