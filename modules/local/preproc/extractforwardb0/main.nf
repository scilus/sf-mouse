process PREPROC_EXTRACTFORWARDB0 {
    tag "$meta.id"
    label 'process_single'
    container "scilus/scilus:2.2.2"

    input:
        tuple val(meta), path(corrected_b0s)

    output:
        tuple val(meta), path("*__forward_b0.nii.gz"), emit: b0
        path "versions.yml", emit: versions

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    mrconvert $corrected_b0s ${prefix}__forward_b0.nii.gz -coord 3 0 -axes 0,1,2
    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        mrtrix: \$(mrconvert -version 2>&1 | sed -n 's/== mrconvert \\([0-9.]\\+\\).*/\\1/p')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch ${prefix}__forward_b0.nii.gz versions.yml
    """
}
