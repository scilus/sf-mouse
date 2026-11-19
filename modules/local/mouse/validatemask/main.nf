process MOUSE_VALIDATEMASK {
    tag "$meta.id"
    label 'process_single'
    container "scilus/scilus:2.2.2"

    input:
        tuple val(meta), path(reference, name: 'reference.nii.gz'), path(mask, name: 'input_mask.nii.gz')

    output:
        tuple val(meta), path("*__validated_mask.nii.gz"), emit: mask
        path "versions.yml", emit: versions

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    /opt/venvs/scilpy/bin/python -c '
    import sys
    import nibabel as nib
    import numpy as np
    reference, mask = (nib.load(path) for path in sys.argv[1:])
    if len(mask.shape) != 3 or reference.shape[:3] != mask.shape or not np.allclose(reference.affine, mask.affine, atol=1e-4, rtol=0):
        sys.exit("Mask must be a 3D image on the reference DWI grid.")
    values = np.asanyarray(mask.dataobj)
    if not np.isfinite(values).all() or np.any(values < 0) or not np.any(values > 0):
        sys.exit("Mask must contain finite, non-negative values and at least one positive voxel.")
    ' '$reference' '$mask'
    cp '$mask' ${prefix}__validated_mask.nii.gz
    echo '"${task.process}": {}' > versions.yml
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch ${prefix}__validated_mask.nii.gz versions.yml
    """
}
