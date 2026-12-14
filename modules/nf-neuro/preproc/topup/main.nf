process PREPROC_TOPUP {
    tag "$meta.id"
    label 'process_medium'

    container "scilus/scilus:2.2.2"

    input:
        tuple val(meta), path(dwi), path(bval), path(bvec), path(b0), path(rev_dwi), path(rev_bval), path(rev_bvec), path(rev_b0)
        tuple val(config_topup), path(config_topup_file, name: 'sfmouse_topup_custom.cnf')

    output:
        tuple val(meta), path("*__corrected_b0s.nii.gz"), emit: topup_corrected_b0s
        tuple val(meta), path("*_fieldcoef.nii.gz")     , emit: topup_fieldcoef
        tuple val(meta), path("*_movpar.txt")           , emit: topup_movpart
        tuple val(meta), path("*__rev_b0_warped.nii.gz"), emit: rev_b0_warped
        tuple val(meta), path("*__rev_b0_mean.nii.gz")  , emit: rev_b0_mean
        tuple val(meta), path("*__b0_mean.nii.gz")      , emit: b0_mean
        tuple val(meta), path("*_b0_topup_mqc.gif")     , emit: mqc   , optional: true
        path "versions.yml"                             , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"

    def prefix_topup = task.ext.prefix_topup ?: ""
    config_topup = config_topup_file ?: (config_topup ?: task.ext.default_config_topup)
    def encoding = meta.dir ?: (task.ext.encoding ?: "")
    def readout = meta.readout ?: (task.ext.readout ?: "")
    def b0_thr_extract_b0 = task.ext.b0_thr_extract_b0 ?: ""
    def run_qc = task.ext.run_qc
    def nthreads = task.ext.single_thread ? 1 : task.cpus

    """
    export ITK_GLOBAL_DEFAULT_NUMBER_OF_THREADS=${task.ext.single_thread ? 1 : task.cpus}
    export OMP_NUM_THREADS=${task.ext.single_thread ? 1 : task.cpus}
    export ANTS_RANDOM_SEED=${task.ext.ants_rng_seed ?: 1234}

    if [[ -f "$b0" ]];
    then
        scil_volume_math concatenate $b0 $b0 ${prefix}__concatenated_b0.nii.gz --data_type float32
        scil_volume_math mean ${prefix}__concatenated_b0.nii.gz ${prefix}__b0_mean.nii.gz
    else
        scil_dwi_extract_b0 $dwi $bval $bvec ${prefix}__b0_mean.nii.gz --mean --b0_threshold $b0_thr_extract_b0 --skip_b0_check
    fi

    if [[ -f "$rev_b0" ]];
    then
        scil_volume_math concatenate $rev_b0 $rev_b0 ${prefix}__concatenated_rev_b0.nii.gz --data_type float32
        scil_volume_math mean ${prefix}__concatenated_rev_b0.nii.gz ${prefix}__rev_b0_mean.nii.gz
    else
        scil_dwi_extract_b0 $rev_dwi $rev_bval $rev_bvec ${prefix}__rev_b0_mean.nii.gz --mean --b0_threshold $b0_thr_extract_b0 --skip_b0_check
    fi

    antsRegistrationSyNQuick.sh -d 3 -f ${prefix}__b0_mean.nii.gz -m ${prefix}__rev_b0_mean.nii.gz -o output -t r -e 1
    mv outputWarped.nii.gz ${prefix}__rev_b0_warped.nii.gz
    scil_dwi_prepare_topup_command ${prefix}__b0_mean.nii.gz ${prefix}__rev_b0_warped.nii.gz\
        --config $config_topup\
        --encoding_direction $encoding\
        --readout $readout --out_prefix $prefix_topup\
        --out_script \
        --topup_options=\"--nthr=$nthreads\" -f
    sh topup.sh
    cp corrected_b0s.nii.gz ${prefix}__corrected_b0s.nii.gz

    # QC
    if $run_qc;
    then
        extract_dim=\$(mrinfo ${prefix}__b0_mean.nii.gz -size)
        mrconvert ${prefix}__b0_mean.nii.gz ${prefix}__b0_mean_viz.nii.gz -stride -1,2,3
        mrconvert ${prefix}__rev_b0_mean.nii.gz ${prefix}__rev_b0_mean_viz.nii.gz -stride -1,2,3
        mrconvert ${prefix}__corrected_b0s.nii.gz ${prefix}__corrected_b0s_viz.nii.gz -stride -1,2,3

        # Get the middle slice
        read sagittal_dim coronal_dim axial_dim <<< "\${extract_dim}"
        coronal_dim=\$((\$coronal_dim / 2))
        axial_dim=\$((\$axial_dim / 2))
        sagittal_dim=\$((\$sagittal_dim / 2))

        scil_volume_math lower_threshold_otsu ${prefix}__b0_mean_viz.nii.gz ${prefix}__qc_foreground_mask.nii.gz

        fslsplit ${prefix}__corrected_b0s_viz.nii.gz ${prefix}__ -t
        normalize_pair_for_qc() {
            local before_image=\$1
            local after_image=\$2
            local before_output=\$3
            local after_output=\$4
            local before_stats=\$(fslstats "\${before_image}" -k ${prefix}__qc_foreground_mask.nii.gz -P 50 -P 99)
            local after_stats=\$(fslstats "\${after_image}" -k ${prefix}__qc_foreground_mask.nii.gz -P 50 -P 99)
            local before_median before_p99 after_median after_p99
            read -r before_median before_p99 <<< "\${before_stats}"
            read -r after_median after_p99 <<< "\${after_stats}"

            if ! awk -v bm="\${before_median}" -v bp="\${before_p99}" \
                -v am="\${after_median}" -v ap="\${after_p99}" \
                'BEGIN { exit !(bm > 0 && bp > 0 && am > 0 && ap > 0) }'; then
                echo "Could not calculate positive masked intensity percentiles for QC images." >&2
                return 1
            fi

            local display_range=\$(awk -v bm="\${before_median}" -v bp="\${before_p99}" \
                -v am="\${after_median}" -v ap="\${after_p99}" \
                'BEGIN { a=bp/bm; b=ap/am; print (a > b ? a : b) }')
            fslmaths "\${before_image}" -thr 0 -div "\${before_median}" -div "\${display_range}" \
                -min 1 -thr 0.02 -sqrt -mul 255 "\${before_output}" -odt char
            fslmaths "\${after_image}" -thr 0 -div "\${after_median}" -div "\${display_range}" \
                -min 1 -thr 0.02 -sqrt -mul 255 "\${after_output}" -odt char
        }

        normalize_pair_for_qc \
            ${prefix}__b0_mean_viz.nii.gz ${prefix}__0000.nii.gz \
            ${prefix}__forward_before.nii.gz ${prefix}__forward_after.nii.gz
        normalize_pair_for_qc \
            ${prefix}__rev_b0_mean_viz.nii.gz ${prefix}__0001.nii.gz \
            ${prefix}__reverse_before.nii.gz ${prefix}__reverse_after.nii.gz

        for image in forward_before forward_after reverse_before reverse_after;
        do
            viz_params="--display_slice_number --display_lr --size 512 512"
            scil_viz_volume_screenshot ${prefix}__\${image}.nii.gz ${prefix}__\${image}_coronal.png \${viz_params} --slices \${coronal_dim} --axis coronal
            scil_viz_volume_screenshot ${prefix}__\${image}.nii.gz ${prefix}__\${image}_axial.png \${viz_params} --slices \${axial_dim} --axis axial
            scil_viz_volume_screenshot ${prefix}__\${image}.nii.gz ${prefix}__\${image}_sagittal.png \${viz_params} --slices \${sagittal_dim} --axis sagittal

            if [[ \$image == *_before ]];
            then
                title="Before"
            else
                title="After"
            fi

            convert +append ${prefix}__\${image}_coronal_slice_\${coronal_dim}.png \
                    ${prefix}__\${image}_axial_slice_\${axial_dim}.png  \
                    ${prefix}__\${image}_sagittal_slice_\${sagittal_dim}.png \
                    ${prefix}__\${image}.png
            convert -annotate +80+45 "\${title}" -fill white -pointsize 30 ${prefix}__\${image}.png ${prefix}__\${image}.png
        done

        convert -delay 80 -loop 0 \
                ${prefix}__forward_before.png ${prefix}__forward_after.png \
                ${prefix}__b0_topup_mqc.gif

        convert -delay 80 -loop 0 \
                ${prefix}__reverse_before.png ${prefix}__reverse_after.png \
                ${prefix}__rev_b0_topup_mqc.gif
    fi

    rm -rf *png
    rm -rf *norm*
    rm -f ${prefix}__forward_before.nii.gz ${prefix}__forward_after.nii.gz \
        ${prefix}__reverse_before.nii.gz ${prefix}__reverse_after.nii.gz
    rm -f ${prefix}__qc_foreground_mask.nii.gz

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        scilpy: \$(uv pip -q -n list | grep scilpy | tr -s ' ' | cut -d' ' -f2)
        ants: \$(antsRegistration --version | grep "Version" | sed -E 's/.*: v?([0-9.a-zA-Z-]+).*/\\1/')
        fsl: \$(flirt -version 2>&1 | sed -E 's/.*version ([0-9.]+).*/\\1/')
        mrtrix: \$(mrinfo -version 2>&1 | grep "== mrinfo" | sed -E 's/== mrinfo ([0-9.]+).*/\\1/')
        imagemagick: \$(convert -version | grep "Version:" | sed -E 's/.*ImageMagick ([0-9.-]+).*/\\1/')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    def prefix_topup = task.ext.prefix_topup ? task.ext.prefix_topup : ""

    """
    set +e
    function handle_code () {
    local code=\$?
    ignore=( 1 )
    [[ " \${ignore[@]} " =~ " \$code " ]] || exit \$code
    }
    trap 'handle_code' ERR

    scil_volume_math -h
    scil_dwi_extract_b0 -h
    antsRegistrationSyNQuick.sh
    scil_dwi_prepare_topup_command -h

    touch ${prefix}__corrected_b0s.nii.gz
    touch ${prefix}__rev_b0_warped.nii.gz
    touch ${prefix}__rev_b0_mean.nii.gz
    touch ${prefix}__b0_mean.nii.gz
    touch ${prefix}__rev_b0_topup_mqc.gif
    touch ${prefix}__b0_topup_mqc.gif
    touch ${prefix_topup}_fieldcoef.nii.gz
    touch ${prefix_topup}_movpar.txt

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        scilpy: \$(uv pip -q -n list | grep scilpy | tr -s ' ' | cut -d' ' -f2)
        ants: \$(antsRegistration --version | grep "Version" | sed -E 's/.*: v?([0-9.a-zA-Z-]+).*/\\1/')
        fsl: \$(flirt -version 2>&1 | sed -E 's/.*version ([0-9.]+).*/\\1/')
        mrtrix: \$(mrinfo -version 2>&1 | grep "== mrinfo" | sed -E 's/== mrinfo ([0-9.]+).*/\\1/')
        imagemagick: \$(convert -version | sed -n 's/.*ImageMagick \\([0-9]\\{1,\\}\\.[0-9]\\{1,\\}\\.[0-9]\\{1,\\}\\).*/\\1/p')
    END_VERSIONS
    """
}
