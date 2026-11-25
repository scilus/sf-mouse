process QC_MULTIQC {
    tag "$meta.id"
    label 'process_single'

    conda "${moduleDir}/environment.yml"
    container "gagnonanthony/multiqc-neuroimaging:0.1.4"
        containerOptions((workflow.containerEngine == 'docker') ? '--entrypoint "" --user $(id -u):$(id -g)' : '')

    input:
    tuple val(meta), path(qc_images)
    path  multiqc_files
    path(multiqc_config)
    path(extra_multiqc_config)
    path(multiqc_logo)
    path(replace_names)
    path(sample_names)

    output:
    val (meta)                 , emit: meta // meta field required for linting.
    path "*.html"              , emit: report
    path "*_data"              , emit: data
    path "*_plots"             , optional:true, emit: plots
    path "versions.yml"        , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args ?: ''
    def prefix = "--filename ${meta.id}_multiqc_report"
    def config = multiqc_config ? "--config $multiqc_config" : ''
    def extra_config = extra_multiqc_config ? "--config $extra_multiqc_config" : ''
    def logo = multiqc_logo ? "--cl-config 'custom_logo: \"${multiqc_logo}\"'" : ''
    def replace = replace_names ? "--replace-names ${replace_names}" : ''
    def samples = sample_names ? "--sample-names ${sample_names}" : ''
    def single_subject = task.ext.single_subject ? "--single-subject-report" : ""
    def atlas_name = task.ext.atlas_name ? "--atlas-name ${task.ext.atlas_name}" : ''
    def subcortical_rois = task.ext.subcortical_rois ? "--subcortical-rois ${task.ext.subcortical_rois}" : ''

    """
    fd_plot_args=()
    fd_files=(*dwi_eddy_restricted_movement_rms.txt)
    if [[ -n "$single_subject" && -f "\${fd_files[0]}" ]]; then
        fd_ymax=\$(awk '
            NF == 0 { next }
            NF != 2 || \$2 !~ /^[+]?[0-9]*[.]?[0-9]+([eE][+-]?[0-9]+)?\$/ {
                print "Invalid framewise displacement in " FILENAME ":" FNR > "/dev/stderr"
                invalid = 1
                exit 1
            }
            { count++; if (\$2 > maximum) maximum = \$2 }
            END {
                if (invalid) exit 1
                if (!count) {
                    print "No framewise displacement values found." > "/dev/stderr"
                    exit 1
                }
                # A zero-motion series still needs a nonzero axis range.
                printf "%.1e", (maximum > 0 ? maximum * 1.2 : 0.001)
            }
        ' "\${fd_files[@]}")
        # Keep MultiQC's annotation padding within the rounded ceiling.
        fd_plot_args=(--cl-config "custom_plot_config: {fd_single_subject_plot: {ymin: 0, ymax: \${fd_ymax}, y_clipmax: \${fd_ymax}}}")
    fi

    multiqc \\
        --force \\
        $args \\
        $config \\
        $prefix \\
        $extra_config \\
        $logo \\
        $replace \\
        $samples \\
        $single_subject \\
        $atlas_name \\
        $subcortical_rois \\
        "\${fd_plot_args[@]}" \\
        .

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        multiqc: \$( multiqc --version | sed -e "s/multiqc, version //g" )
        neuroimaging: \$( pip list | grep neuroimaging | awk '{print \$2}' )
    END_VERSIONS
    """

    stub:
    def prefix = "${meta.id}" // No timestamp in stub, otherwise tests will fail.

    """
    multiqc --help

    mkdir ${prefix}_multiqc_data
    mkdir ${prefix}_multiqc_plots
    touch ${prefix}_multiqc_report.html

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        multiqc: \$( multiqc --version | sed -e "s/multiqc, version //g" )
        neuroimaging: \$( pip list | grep neuroimaging | awk '{print \$2}' )
    END_VERSIONS
    """
}
