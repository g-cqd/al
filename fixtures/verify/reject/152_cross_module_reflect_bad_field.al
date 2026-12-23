/// Adversarial soundness fixture #152: failing cross-module `#assert(reflect.fieldName(...))`
/// on imported `ObjectHandle` MUST fail `al verify --auto`.
proven mod fixtures.verify.reject.cross_module_reflect_bad_field

use al.std.core.object_pool

#assert(reflect.fieldName(ObjectHandle, 0) == "wrongField")

pub fun ok() -> u64 { 1 }
