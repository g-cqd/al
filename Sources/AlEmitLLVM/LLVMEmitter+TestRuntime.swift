internal import Foundation

/// Process-scoped, spinlock-synchronized test assertion diagnostic, trap-probe, and heap-leak runtime IR.
///
/// Using an acquire/release atomic spinlock over process-global state ensures assertions fired on
/// child worker threads (`TaskGroup.run`, `async let`, closures) reliably propagate back to the
/// enclosing test across ORC JIT, fork-isolated AOT, and `--sanitize=thread` (TSan) without data races.
extension LLVMEmitter {
    static func emitTestRuntimeHelpers(
        _ reqs: RuntimeRequirements,
        nativeFns: Set<String>,
        sanitizeThread: Bool = false
    ) -> String {
        guard reqs.needsTestRuntime else { return "" }
        var out = ""
        if !nativeFns.contains("snprintf") {
            out += "declare i32 @snprintf(ptr, i64, ptr, ...)\n"
        }
        if reqs.needsTestTrapRuntime {
            if !nativeFns.contains("fflush") { out += "declare i32 @fflush(ptr)\n" }
            if !nativeFns.contains("fork") { out += "declare i32 @fork()\n" }
            if !nativeFns.contains("waitpid") { out += "declare i32 @waitpid(i32, ptr, i32)\n" }
            if !nativeFns.contains("_exit") { out += "declare void @_exit(i32)\n" }
        }
        let tsan = sanitizeThread ? " sanitize_thread" : ""
        out += testRuntimeGlobalsAndCoreIR.replacingOccurrences(of: "__TSAN__", with: tsan)
        if reqs.needsTestTrapRuntime {
            out += testTrapRuntimeIR.replacingOccurrences(of: "__TSAN__", with: tsan)
        }
        if reqs.needsTestLeakCheck {
            out += testLeakRuntimeIR.replacingOccurrences(of: "__TSAN__", with: tsan)
        }
        return out + "\n"
    }

    private static let testRuntimeGlobalsAndCoreIR = """
        @__al_test_msg_lock = internal global i32 0, align 4
        @__al_test_fail_count = internal global i32 0, align 4
        @__al_test_msg_len = internal global i32 0, align 4
        @__al_test_msg_buf = internal global [512 x i8] zeroinitializer, align 1
        @.al_test_fmt_i64 = private unnamed_addr constant [32 x i8] c"%s [left=%lld, right=%lld]%s%s\\00\\00"
        @.al_test_fmt_u64 = private unnamed_addr constant [32 x i8] c"%s [left=%llu, right=%llu]%s%s\\00\\00"
        @.al_test_fmt_f64 = private unnamed_addr constant [28 x i8] c"%s [left=%g, right=%g]%s%s\\00\\00"
        @.al_test_fmt_bool = private unnamed_addr constant [28 x i8] c"%s [left=%s, right=%s]%s%s\\00\\00"
        @.al_test_fmt_note = private unnamed_addr constant [7 x i8] c"%s%s%s\\00"
        @.al_test_sep = private unnamed_addr constant [3 x i8] c": \\00"
        @.al_test_empty = private unnamed_addr constant [1 x i8] c"\\00"
        @.al_test_true = private unnamed_addr constant [5 x i8] c"true\\00"
        @.al_test_false = private unnamed_addr constant [6 x i8] c"false\\00"
        @.al_test_uncaught = private unnamed_addr constant [28 x i8] c"uncaught error thrown in it\\00"

        define internal void @__al_test_lock() nounwind__TSAN__ {
        entry:
          br label %spin
        spin:
          %prev = atomicrmw xchg ptr @__al_test_msg_lock, i32 1 acquire, align 4
          %busy = icmp ne i32 %prev, 0
          br i1 %busy, label %spin, label %acquired
        acquired:
          ret void
        }

        define internal void @__al_test_unlock() nounwind__TSAN__ {
        entry:
          store atomic i32 0, ptr @__al_test_msg_lock release, align 4
          ret void
        }

        define internal void @__al_test_reset() nounwind__TSAN__ {
        entry:
          call void @__al_test_lock()
          store i32 0, ptr @__al_test_fail_count, align 4
          store i32 0, ptr @__al_test_msg_len, align 4
          store i8 0, ptr @__al_test_msg_buf, align 1
          call void @__al_test_unlock()
          ret void
        }

        define internal zeroext i1 @__al_test_has_failed() nounwind__TSAN__ {
        entry:
          call void @__al_test_lock()
          %fc = load i32, ptr @__al_test_fail_count, align 4
          call void @__al_test_unlock()
          %res = icmp ne i32 %fc, 0
          ret i1 %res
        }

        define ptr @__al_test_failure_message() nounwind__TSAN__ {
        entry:
          call void @__al_test_lock()
          call void @__al_test_unlock()
          ret ptr @__al_test_msg_buf
        }

        define internal void @__al_test_append_msg(ptr %src) nounwind__TSAN__ {
        entry:
          call void @__al_test_lock()
          %fc0 = load i32, ptr @__al_test_fail_count, align 4
          %fc1 = add i32 %fc0, 1
          store i32 %fc1, ptr @__al_test_fail_count, align 4
          %len0 = load i32, ptr @__al_test_msg_len, align 4
          %full = icmp sge i32 %len0, 508
          br i1 %full, label %done, label %maybe_sep
        maybe_sep:
          %has_prev = icmp sgt i32 %len0, 0
          br i1 %has_prev, label %add_sep, label %copy_init
        add_sep:
          %p_semi = getelementptr inbounds [512 x i8], ptr @__al_test_msg_buf, i64 0, i32 %len0
          store i8 59, ptr %p_semi, align 1
          %l_s1 = add i32 %len0, 1
          %p_sp = getelementptr inbounds [512 x i8], ptr @__al_test_msg_buf, i64 0, i32 %l_s1
          store i8 32, ptr %p_sp, align 1
          %l_s2 = add i32 %len0, 2
          br label %copy_init
        copy_init:
          %start = phi i32 [ %len0, %maybe_sep ], [ %l_s2, %add_sep ]
          br label %loop
        loop:
          %di = phi i32 [ %start, %copy_init ], [ %di_next, %loop_store ]
          %si = phi i32 [ 0, %copy_init ], [ %si_next, %loop_store ]
          %room = icmp slt i32 %di, 511
          br i1 %room, label %loop_read, label %finish
        loop_read:
          %sp = getelementptr inbounds i8, ptr %src, i32 %si
          %ch = load i8, ptr %sp, align 1
          %is_nul = icmp eq i8 %ch, 0
          br i1 %is_nul, label %finish, label %loop_store
        loop_store:
          %is_ctrl = icmp ult i8 %ch, 32
          %safe_ch = select i1 %is_ctrl, i8 32, i8 %ch
          %dp = getelementptr inbounds [512 x i8], ptr @__al_test_msg_buf, i64 0, i32 %di
          store i8 %safe_ch, ptr %dp, align 1
          %di_next = add i32 %di, 1
          %si_next = add i32 %si, 1
          br label %loop
        finish:
          %end_pos = phi i32 [ %di, %loop ], [ %di, %loop_read ]
          %nul_p = getelementptr inbounds [512 x i8], ptr @__al_test_msg_buf, i64 0, i32 %end_pos
          store i8 0, ptr %nul_p, align 1
          store i32 %end_pos, ptr @__al_test_msg_len, align 4
          br label %done
        done:
          call void @__al_test_unlock()
          ret void
        }

        define internal void @__al_test_record_note(ptr %head, ptr %note) nounwind__TSAN__ {
        entry:
          %buf = alloca [256 x i8], align 1
          %n0 = load i8, ptr %note, align 1
          %has_n = icmp ne i8 %n0, 0
          %sep = select i1 %has_n, ptr @.al_test_sep, ptr @.al_test_empty
          %_w = call i32 (ptr, i64, ptr, ...) @snprintf(ptr %buf, i64 256, ptr @.al_test_fmt_note, ptr %head, ptr %sep, ptr %note)
          call void @__al_test_append_msg(ptr %buf)
          ret void
        }

        define internal void @__al_test_record_cmp_i64(ptr %head, ptr %note, i64 %lhs, i64 %rhs) nounwind__TSAN__ {
        entry:
          %buf = alloca [256 x i8], align 1
          %n0 = load i8, ptr %note, align 1
          %has_n = icmp ne i8 %n0, 0
          %sep = select i1 %has_n, ptr @.al_test_sep, ptr @.al_test_empty
          %_w = call i32 (ptr, i64, ptr, ...) @snprintf(ptr %buf, i64 256, ptr @.al_test_fmt_i64, ptr %head, i64 %lhs, i64 %rhs, ptr %sep, ptr %note)
          call void @__al_test_append_msg(ptr %buf)
          ret void
        }

        define internal void @__al_test_record_cmp_u64(ptr %head, ptr %note, i64 %lhs, i64 %rhs) nounwind__TSAN__ {
        entry:
          %buf = alloca [256 x i8], align 1
          %n0 = load i8, ptr %note, align 1
          %has_n = icmp ne i8 %n0, 0
          %sep = select i1 %has_n, ptr @.al_test_sep, ptr @.al_test_empty
          %_w = call i32 (ptr, i64, ptr, ...) @snprintf(ptr %buf, i64 256, ptr @.al_test_fmt_u64, ptr %head, i64 %lhs, i64 %rhs, ptr %sep, ptr %note)
          call void @__al_test_append_msg(ptr %buf)
          ret void
        }

        define internal void @__al_test_record_cmp_f64(ptr %head, ptr %note, double %lhs, double %rhs) nounwind__TSAN__ {
        entry:
          %buf = alloca [256 x i8], align 1
          %n0 = load i8, ptr %note, align 1
          %has_n = icmp ne i8 %n0, 0
          %sep = select i1 %has_n, ptr @.al_test_sep, ptr @.al_test_empty
          %_w = call i32 (ptr, i64, ptr, ...) @snprintf(ptr %buf, i64 256, ptr @.al_test_fmt_f64, ptr %head, double %lhs, double %rhs, ptr %sep, ptr %note)
          call void @__al_test_append_msg(ptr %buf)
          ret void
        }

        define internal void @__al_test_record_cmp_bool(ptr %head, ptr %note, i1 %lhs, i1 %rhs) nounwind__TSAN__ {
        entry:
          %buf = alloca [256 x i8], align 1
          %n0 = load i8, ptr %note, align 1
          %has_n = icmp ne i8 %n0, 0
          %sep = select i1 %has_n, ptr @.al_test_sep, ptr @.al_test_empty
          %ls = select i1 %lhs, ptr @.al_test_true, ptr @.al_test_false
          %rs = select i1 %rhs, ptr @.al_test_true, ptr @.al_test_false
          %_w = call i32 (ptr, i64, ptr, ...) @snprintf(ptr %buf, i64 256, ptr @.al_test_fmt_bool, ptr %head, ptr %ls, ptr %rs, ptr %sep, ptr %note)
          call void @__al_test_append_msg(ptr %buf)
          ret void
        }

        """

    private static let testTrapRuntimeIR = """
        @.al_test_fmt_fork_err = private unnamed_addr constant [25 x i8] c"expectTrap: fork failed\\00\\00"
        @.al_test_fmt_memfault = private unnamed_addr constant [58 x i8] c"expectTrap: memory fault (SIGSEGV/SIGBUS) instead of trap\\00"
        @.al_test_fmt_notrap = private unnamed_addr constant [45 x i8] c"expectTrap: block completed without trapping\\00"

        define internal void @__al_test_expect_trap(ptr %fn, ptr %env, ptr %note) nounwind__TSAN__ {
        entry:
          %_fl = call i32 @fflush(ptr null)
          %pid = call i32 @fork()
          %is_child = icmp eq i32 %pid, 0
          br i1 %is_child, label %child, label %parent
        child:
          call void %fn(ptr %env)
          call void @_exit(i32 0)
          unreachable
        parent:
          %fork_err = icmp slt i32 %pid, 0
          br i1 %fork_err, label %fail_fork, label %wait_child
        wait_child:
          %st_slot = alloca i32, align 4
          store i32 0, ptr %st_slot, align 4
          %_wp = call i32 @waitpid(i32 %pid, ptr %st_slot, i32 0)
          %st = load i32, ptr %st_slot, align 4
          %sig = and i32 %st, 127
          %is_trap = icmp eq i32 %sig, 5
          %is_abrt = icmp eq i32 %sig, 6
          %is_ill = icmp eq i32 %sig, 4
          %is_fpe = icmp eq i32 %sig, 8
          %t1 = or i1 %is_trap, %is_abrt
          %t2 = or i1 %is_ill, %is_fpe
          %ok_trap = or i1 %t1, %t2
          br i1 %ok_trap, label %done, label %check_fault
        check_fault:
          %is_segv = icmp eq i32 %sig, 11
          %is_bus = icmp eq i32 %sig, 10
          %is_memfault = or i1 %is_segv, %is_bus
          br i1 %is_memfault, label %fail_fault, label %fail_no_trap
        fail_fork:
          call void @__al_test_append_msg(ptr @.al_test_fmt_fork_err)
          br label %done
        fail_fault:
          call void @__al_test_record_note(ptr @.al_test_fmt_memfault, ptr %note)
          br label %done
        fail_no_trap:
          call void @__al_test_record_note(ptr @.al_test_fmt_notrap, ptr %note)
          br label %done
        done:
          ret void
        }

        """

    private static let testLeakRuntimeIR = """
        @__al_test_live_allocs = internal global i64 0, align 8
        @.al_test_fmt_leak = private unnamed_addr constant [44 x i8] c"heap leak detected: %lld unfreed allocation\\00"
        @.al_test_fmt_ufree = private unnamed_addr constant [44 x i8] c"heap imbalance detected: %lld extra free(s)\\00"

        define internal void @__al_test_reset_leaks() nounwind__TSAN__ {
        entry:
          store atomic i64 0, ptr @__al_test_live_allocs seq_cst, align 8
          ret void
        }

        define internal ptr @__al_test_alloc(i64 %count, i64 %elem_size) nounwind__TSAN__ {
        entry:
          %p = call ptr @calloc(i64 %count, i64 %elem_size)
          %non_null = icmp ne ptr %p, null
          br i1 %non_null, label %track, label %done
        track:
          %_prev = atomicrmw add ptr @__al_test_live_allocs, i64 1 seq_cst, align 8
          br label %done
        done:
          ret ptr %p
        }

        define internal void @__al_test_free(ptr %p) nounwind__TSAN__ {
        entry:
          %non_null = icmp ne ptr %p, null
          br i1 %non_null, label %track, label %done
        track:
          %_prev = atomicrmw sub ptr @__al_test_live_allocs, i64 1 seq_cst, align 8
          call void @free(ptr %p)
          br label %done
        done:
          ret void
        }

        define internal void @__al_test_check_leaks() nounwind__TSAN__ {
        entry:
          %live = load atomic i64, ptr @__al_test_live_allocs seq_cst, align 8
          %is_zero = icmp eq i64 %live, 0
          br i1 %is_zero, label %done, label %report
        report:
          %buf = alloca [128 x i8], align 1
          %is_leak = icmp sgt i64 %live, 0
          br i1 %is_leak, label %rep_leak, label %rep_extra
        rep_leak:
          %_wl = call i32 (ptr, i64, ptr, ...) @snprintf(ptr %buf, i64 128, ptr @.al_test_fmt_leak, i64 %live)
          call void @__al_test_append_msg(ptr %buf)
          br label %done
        rep_extra:
          %extra = sub i64 0, %live
          %_we = call i32 (ptr, i64, ptr, ...) @snprintf(ptr %buf, i64 128, ptr @.al_test_fmt_ufree, i64 %extra)
          call void @__al_test_append_msg(ptr %buf)
          br label %done
        done:
          ret void
        }

        """
}
