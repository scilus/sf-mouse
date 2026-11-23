include { topupB0Threshold; eddyBRange } from '../../main.nf'
include { eddyMaskMethod } from '../../subworkflows/local/brain_mask/validation.nf'

workflow {
    def fail = { message, Closure action ->
        try {
            action.call()
            throw new AssertionError("Expected failure containing ${message}")
        } catch (Exception e) {
            def causes = [e, e.cause, e.cause?.cause, e.cause?.cause?.cause]
            assert causes.any { it?.message?.contains(message) }: causes
        }
    }

    [true, 'true', 'TRUE'].each { value ->
        assert eddyMaskMethod(null, value) == 'antspynet'
    }
    [false, 'false', 'FALSE'].each { value ->
        assert eddyMaskMethod(null, value) == 'nnunet'
    }
    [true, false, 'true', 'false'].each { invivo ->
        ['nnunet', 'antspynet', 'supplied'].each { method ->
            assert eddyMaskMethod(method, invivo) == method
        }
    }
    fail.call('invivo must be true or false', { eddyMaskMethod('nnunet', 'invalid') })
    fail.call('eddy_mask_method must be one of nnunet, antspynet, supplied', { eddyMaskMethod('invalid', false) })

    assert eddyBRange(null) == null
    [1, '1', 150, '150', '2147483647'].each { value ->
        assert topupB0Threshold(value) == Integer.parseInt(value.toString())
        assert eddyBRange(value) == Integer.parseInt(value.toString())
    }
    [null, 0, '0', '-1', 'nope', '150;echo', '1.5', '2147483648'].each { value ->
        fail.call('b0_threshold must be a positive integer when run_topup is enabled',
            { topupB0Threshold(value) })
        if (value != null) {
            fail.call('eddy_b_range must be a positive integer', { eddyBRange(value) })
        }
    }
    println 'TOPUP_VALIDATION_TESTS_PASSED'
}
