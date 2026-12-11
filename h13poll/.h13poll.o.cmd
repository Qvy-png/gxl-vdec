savedcmd_h13poll.o := aarch64-linux-gnu-gcc -Wp,-MMD,./.h13poll.o.d -nostdinc -I/kernel/arch/arm64/include -I/kernel/arch/arm64/include/generated -I/kernel/include -I/kernel/include -I/kernel/arch/arm64/include/uapi -I/kernel/arch/arm64/include/generated/uapi -I/kernel/include/uapi -I/kernel/include/generated/uapi -include /kernel/include/linux/compiler-version.h -include /kernel/include/linux/kconfig.h -include /kernel/include/linux/compiler_types.h -D__KERNEL__ -mlittle-endian -DCC_USING_PATCHABLE_FUNCTION_ENTRY -DKASAN_SHADOW_SCALE_SHIFT= -fshort-wchar -funsigned-char -fno-common -fno-PIE -fno-strict-aliasing -std=gnu11 -fms-extensions -mgeneral-regs-only -DCONFIG_CC_HAS_K_CONSTRAINT=1 -Wno-psabi -mabi=lp64 -fno-asynchronous-unwind-tables -fno-unwind-tables -mbranch-protection=pac-ret -Wa,-march=armv8.5-a -DARM64_ASM_ARCH='"armv8.5-a"' -DKASAN_SHADOW_SCALE_SHIFT= -fno-delete-null-pointer-checks -O2 -fno-allow-store-data-races -fstack-protector-strong -fno-omit-frame-pointer -fno-optimize-sibling-calls -ftrivial-auto-var-init=zero -fno-stack-clash-protection -fpatchable-function-entry=4,2 -fmin-function-alignment=8 -fstrict-flex-arrays=3 -fno-strict-overflow -fno-stack-check -fconserve-stack -fno-builtin-wcslen -Wall -Wextra -Wundef -Werror=implicit-function-declaration -Werror=implicit-int -Werror=return-type -Werror=strict-prototypes -Wno-format-security -Wno-trigraphs -Wno-frame-address -Wno-address-of-packed-member -Wmissing-declarations -Wmissing-prototypes -Wframe-larger-than=1024 -Wno-main -Wno-type-limits -Wno-dangling-pointer -Wvla-larger-than=1 -Wno-pointer-sign -Wcast-function-type -Wno-array-bounds -Wno-stringop-overflow -Wno-alloc-size-larger-than -Wimplicit-fallthrough=5 -Werror=date-time -Werror=incompatible-pointer-types -Werror=designated-init -Wenum-conversion -Wunused -Wno-unused-but-set-variable -Wno-unused-const-variable -Wno-packed-not-aligned -Wno-format-overflow -Wno-format-truncation -Wno-stringop-truncation -Wno-override-init -Wno-missing-field-initializers -Wno-shift-negative-value -Wno-maybe-uninitialized -Wno-sign-compare -Wno-unused-parameter -g -gdwarf-5 -mstack-protector-guard=sysreg -mstack-protector-guard-reg=sp_el0 -mstack-protector-guard-offset=1376  -DMODULE  -DKBUILD_BASENAME='"h13poll"' -DKBUILD_MODNAME='"h13poll"' -D__KBUILD_MODNAME=h13poll -c -o h13poll.o h13poll.c  

source_h13poll.o := h13poll.c

deps_h13poll.o := \
  /kernel/include/linux/compiler-version.h \
    $(wildcard include/config/CC_VERSION_TEXT) \
  /kernel/include/linux/kconfig.h \
    $(wildcard include/config/CPU_BIG_ENDIAN) \
    $(wildcard include/config/BOOGER) \
    $(wildcard include/config/FOO) \
  /kernel/include/linux/compiler_types.h \
    $(wildcard include/config/DEBUG_INFO_BTF) \
    $(wildcard include/config/PAHOLE_HAS_BTF_TAG) \
    $(wildcard include/config/FUNCTION_ALIGNMENT) \
    $(wildcard include/config/CC_HAS_SANE_FUNCTION_ALIGNMENT) \
    $(wildcard include/config/X86_64) \
    $(wildcard include/config/ARM64) \
    $(wildcard include/config/LD_DEAD_CODE_DATA_ELIMINATION) \
    $(wildcard include/config/LTO_CLANG) \
    $(wildcard include/config/HAVE_ARCH_COMPILER_H) \
    $(wildcard include/config/KCSAN) \
    $(wildcard include/config/CC_HAS_ASSUME) \
    $(wildcard include/config/CC_HAS_COUNTED_BY) \
    $(wildcard include/config/FORTIFY_SOURCE) \
    $(wildcard include/config/UBSAN_BOUNDS) \
    $(wildcard include/config/CC_HAS_COUNTED_BY_PTR) \
    $(wildcard include/config/CC_HAS_MULTIDIMENSIONAL_NONSTRING) \
    $(wildcard include/config/CFI) \
    $(wildcard include/config/ARCH_USES_CFI_GENERIC_LLVM_PASS) \
    $(wildcard include/config/CC_HAS_BROKEN_COUNTED_BY_REF) \
    $(wildcard include/config/CC_HAS_ASM_INLINE) \
  /kernel/include/linux/compiler-context-analysis.h \
  /kernel/include/linux/compiler_attributes.h \
  /kernel/include/linux/compiler-gcc.h \
    $(wildcard include/config/ARCH_USE_BUILTIN_BSWAP) \
    $(wildcard include/config/SHADOW_CALL_STACK) \
    $(wildcard include/config/KCOV) \
    $(wildcard include/config/CC_HAS_TYPEOF_UNQUAL) \
  /kernel/arch/arm64/include/asm/compiler.h \
    $(wildcard include/config/ARM64_PTR_AUTH_KERNEL) \
    $(wildcard include/config/ARM64_PTR_AUTH) \
    $(wildcard include/config/BUILTIN_RETURN_ADDRESS_STRIPS_PAC) \
  /kernel/arch/arm64/include/generated/asm/percpu_types.h \
  /kernel/include/asm-generic/percpu_types.h \
  /kernel/include/linux/module.h \
    $(wildcard include/config/MODULES) \
    $(wildcard include/config/SYSFS) \
    $(wildcard include/config/MODULES_TREE_LOOKUP) \
    $(wildcard include/config/LIVEPATCH) \
    $(wildcard include/config/STACKTRACE_BUILD_ID) \
    $(wildcard include/config/ARCH_USES_CFI_TRAPS) \
    $(wildcard include/config/MODULE_SIG) \
    $(wildcard include/config/GENERIC_BUG) \
    $(wildcard include/config/KALLSYMS) \
    $(wildcard include/config/SMP) \
    $(wildcard include/config/TRACEPOINTS) \
    $(wildcard include/config/TREE_SRCU) \
    $(wildcard include/config/BPF_EVENTS) \
    $(wildcard include/config/DEBUG_INFO_BTF_MODULES) \
    $(wildcard include/config/JUMP_LABEL) \
    $(wildcard include/config/TRACING) \
    $(wildcard include/config/EVENT_TRACING) \
    $(wildcard include/config/DYNAMIC_FTRACE) \
    $(wildcard include/config/KPROBES) \
    $(wildcard include/config/HAVE_STATIC_CALL_INLINE) \
    $(wildcard include/config/KUNIT) \
    $(wildcard include/config/PRINTK_INDEX) \
    $(wildcard include/config/MODULE_UNLOAD) \
    $(wildcard include/config/CONSTRUCTORS) \
    $(wildcard include/config/FUNCTION_ERROR_INJECTION) \
    $(wildcard include/config/DYNAMIC_DEBUG_CORE) \
    $(wildcard include/config/MITIGATION_RETPOLINE) \
  /kernel/include/linux/list.h \
    $(wildcard include/config/LIST_HARDENED) \
    $(wildcard include/config/DEBUG_LIST) \
  /kernel/include/linux/container_of.h \
  /kernel/include/linux/build_bug.h \
  /kernel/include/linux/compiler.h \
    $(wildcard include/config/TRACE_BRANCH_PROFILING) \
    $(wildcard include/config/PROFILE_ALL_BRANCHES) \
    $(wildcard include/config/OBJTOOL) \
  /kernel/arch/arm64/include/asm/rwonce.h \
    $(wildcard include/config/LTO) \
  /kernel/include/asm-generic/rwonce.h \
  /kernel/include/linux/kasan-checks.h \
    $(wildcard include/config/KASAN_GENERIC) \
    $(wildcard include/config/KASAN_SW_TAGS) \
  /kernel/include/linux/types.h \
    $(wildcard include/config/HAVE_UID16) \
    $(wildcard include/config/UID16) \
    $(wildcard include/config/ARCH_DMA_ADDR_T_64BIT) \
    $(wildcard include/config/PHYS_ADDR_T_64BIT) \
    $(wildcard include/config/64BIT) \
    $(wildcard include/config/ARCH_32BIT_USTAT_F_TINODE) \
  /kernel/include/uapi/linux/types.h \
  /kernel/arch/arm64/include/generated/uapi/asm/types.h \
  /kernel/include/uapi/asm-generic/types.h \
  /kernel/include/asm-generic/int-ll64.h \
  /kernel/include/uapi/asm-generic/int-ll64.h \
  /kernel/arch/arm64/include/uapi/asm/bitsperlong.h \
  /kernel/include/asm-generic/bitsperlong.h \
  /kernel/include/uapi/asm-generic/bitsperlong.h \
  /kernel/include/uapi/linux/posix_types.h \
  /kernel/include/linux/stddef.h \
  /kernel/include/uapi/linux/stddef.h \
  /kernel/arch/arm64/include/uapi/asm/posix_types.h \
  /kernel/include/uapi/asm-generic/posix_types.h \
  /kernel/include/linux/kcsan-checks.h \
    $(wildcard include/config/KCSAN_WEAK_MEMORY) \
    $(wildcard include/config/KCSAN_IGNORE_ATOMICS) \
  /kernel/include/linux/poison.h \
    $(wildcard include/config/ILLEGAL_POINTER_VALUE) \
  /kernel/include/linux/const.h \
  /kernel/include/vdso/const.h \
  /kernel/include/uapi/linux/const.h \
  /kernel/arch/arm64/include/asm/barrier.h \
    $(wildcard include/config/ARM64_PSEUDO_NMI) \
  /kernel/arch/arm64/include/asm/alternative-macros.h \
  /kernel/include/vdso/bits.h \
  /kernel/arch/arm64/include/asm/cpucaps.h \
    $(wildcard include/config/ARM64_EPAN) \
    $(wildcard include/config/ARM64_SVE) \
    $(wildcard include/config/ARM64_SME) \
    $(wildcard include/config/ARM64_CNP) \
    $(wildcard include/config/ARM64_MTE) \
    $(wildcard include/config/ARM64_BTI) \
    $(wildcard include/config/ARM64_TLB_RANGE) \
    $(wildcard include/config/ARM64_POE) \
    $(wildcard include/config/ARM64_GCS) \
    $(wildcard include/config/ARM64_HAFT) \
    $(wildcard include/config/UNMAP_KERNEL_AT_EL0) \
    $(wildcard include/config/ARM64_ERRATUM_843419) \
    $(wildcard include/config/ARM64_ERRATUM_1742098) \
    $(wildcard include/config/ARM64_ERRATUM_2645198) \
    $(wildcard include/config/ARM64_ERRATUM_2658417) \
    $(wildcard include/config/CAVIUM_ERRATUM_23154) \
    $(wildcard include/config/ARM64_WORKAROUND_DISABLE_CNP) \
    $(wildcard include/config/ARM64_WORKAROUND_REPEAT_TLBI) \
    $(wildcard include/config/ARM64_ERRATUM_3194386) \
    $(wildcard include/config/ARM64_ERRATUM_4193714) \
    $(wildcard include/config/HW_PERF_EVENTS) \
    $(wildcard include/config/ARM64_LSUI) \
  /kernel/arch/arm64/include/generated/asm/cpucap-defs.h \
  /kernel/arch/arm64/include/asm/insn-def.h \
  /kernel/arch/arm64/include/asm/brk-imm.h \
  /kernel/include/linux/stringify.h \
  /kernel/include/asm-generic/barrier.h \
  /kernel/include/linux/stat.h \
  /kernel/arch/arm64/include/asm/stat.h \
    $(wildcard include/config/COMPAT) \
  /kernel/arch/arm64/include/generated/uapi/asm/stat.h \
  /kernel/include/uapi/asm-generic/stat.h \
  /kernel/include/linux/time.h \
    $(wildcard include/config/POSIX_TIMERS) \
  /kernel/include/linux/cache.h \
    $(wildcard include/config/ARCH_HAS_CACHE_LINE_SIZE) \
  /kernel/include/uapi/linux/kernel.h \
  /kernel/include/uapi/linux/sysinfo.h \
  /kernel/include/vdso/cache.h \
  /kernel/arch/arm64/include/asm/cache.h \
    $(wildcard include/config/KASAN_HW_TAGS) \
  /kernel/include/linux/bitops.h \
  /kernel/include/linux/bits.h \
  /kernel/include/uapi/linux/bits.h \
  /kernel/include/linux/overflow.h \
  /kernel/include/linux/limits.h \
  /kernel/include/uapi/linux/limits.h \
  /kernel/include/vdso/limits.h \
  /kernel/include/linux/typecheck.h \
  /kernel/include/asm-generic/bitops/generic-non-atomic.h \
  /kernel/arch/arm64/include/asm/bitops.h \
  /kernel/include/asm-generic/bitops/builtin-__ffs.h \
  /kernel/include/asm-generic/bitops/builtin-ffs.h \
  /kernel/include/asm-generic/bitops/builtin-__fls.h \
  /kernel/include/asm-generic/bitops/builtin-fls.h \
  /kernel/include/asm-generic/bitops/ffz.h \
  /kernel/include/asm-generic/bitops/fls64.h \
  /kernel/include/asm-generic/bitops/sched.h \
  /kernel/include/asm-generic/bitops/hweight.h \
  /kernel/include/asm-generic/bitops/arch_hweight.h \
  /kernel/include/asm-generic/bitops/const_hweight.h \
  /kernel/include/asm-generic/bitops/atomic.h \
  /kernel/include/linux/atomic.h \
  /kernel/arch/arm64/include/asm/atomic.h \
  /kernel/arch/arm64/include/asm/cmpxchg.h \
  /kernel/arch/arm64/include/asm/lse.h \
  /kernel/arch/arm64/include/asm/atomic_ll_sc.h \
    $(wildcard include/config/CC_HAS_K_CONSTRAINT) \
  /kernel/include/linux/export.h \
    $(wildcard include/config/MODVERSIONS) \
    $(wildcard include/config/GENDWARFKSYMS) \
  /kernel/include/linux/linkage.h \
    $(wildcard include/config/ARCH_USE_SYM_ANNOTATIONS) \
  /kernel/arch/arm64/include/asm/linkage.h \
  /kernel/arch/arm64/include/asm/alternative.h \
  /kernel/include/linux/init.h \
    $(wildcard include/config/MEMORY_HOTPLUG) \
    $(wildcard include/config/HAVE_ARCH_PREL32_RELOCATIONS) \
  /kernel/arch/arm64/include/asm/atomic_lse.h \
  /kernel/include/linux/atomic/atomic-arch-fallback.h \
    $(wildcard include/config/GENERIC_ATOMIC64) \
  /kernel/include/linux/atomic/atomic-long.h \
  /kernel/include/linux/atomic/atomic-instrumented.h \
  /kernel/include/linux/instrumented.h \
    $(wildcard include/config/DEBUG_ATOMIC) \
    $(wildcard include/config/DEBUG_ATOMIC_LARGEST_ALIGN) \
  /kernel/include/linux/bug.h \
    $(wildcard include/config/PRINTK) \
    $(wildcard include/config/BUG_ON_DATA_CORRUPTION) \
  /kernel/arch/arm64/include/asm/bug.h \
  /kernel/arch/arm64/include/asm/asm-bug.h \
    $(wildcard include/config/DEBUG_BUGVERBOSE) \
  /kernel/include/asm-generic/bug.h \
    $(wildcard include/config/DEBUG_BUGVERBOSE_DETAILED) \
    $(wildcard include/config/BUG) \
    $(wildcard include/config/GENERIC_BUG_RELATIVE_POINTERS) \
  /kernel/include/linux/instrumentation.h \
    $(wildcard include/config/NOINSTR_VALIDATION) \
  /kernel/include/linux/once_lite.h \
  /kernel/include/linux/panic.h \
    $(wildcard include/config/PANIC_TIMEOUT) \
  /kernel/include/linux/stdarg.h \
  /kernel/include/linux/printk.h \
    $(wildcard include/config/MESSAGE_LOGLEVEL_DEFAULT) \
    $(wildcard include/config/CONSOLE_LOGLEVEL_DEFAULT) \
    $(wildcard include/config/CONSOLE_LOGLEVEL_QUIET) \
    $(wildcard include/config/EARLY_PRINTK) \
    $(wildcard include/config/DYNAMIC_DEBUG) \
  /kernel/include/linux/kern_levels.h \
  /kernel/include/linux/ratelimit_types.h \
  /kernel/include/uapi/linux/param.h \
  /kernel/arch/arm64/include/uapi/asm/param.h \
  /kernel/include/asm-generic/param.h \
    $(wildcard include/config/HZ) \
  /kernel/include/uapi/asm-generic/param.h \
  /kernel/include/linux/spinlock_types_raw.h \
    $(wildcard include/config/DEBUG_SPINLOCK) \
    $(wildcard include/config/DEBUG_LOCK_ALLOC) \
  /kernel/arch/arm64/include/asm/spinlock_types.h \
  /kernel/include/asm-generic/qspinlock_types.h \
    $(wildcard include/config/NR_CPUS) \
  /kernel/include/asm-generic/qrwlock_types.h \
  /kernel/arch/arm64/include/uapi/asm/byteorder.h \
  /kernel/include/linux/byteorder/little_endian.h \
  /kernel/include/uapi/linux/byteorder/little_endian.h \
  /kernel/include/linux/swab.h \
  /kernel/include/uapi/linux/swab.h \
  /kernel/arch/arm64/include/generated/uapi/asm/swab.h \
  /kernel/include/uapi/asm-generic/swab.h \
  /kernel/include/linux/byteorder/generic.h \
  /kernel/include/linux/lockdep_types.h \
    $(wildcard include/config/PROVE_RAW_LOCK_NESTING) \
    $(wildcard include/config/LOCKDEP) \
    $(wildcard include/config/LOCK_STAT) \
  /kernel/include/linux/dynamic_debug.h \
  /kernel/include/linux/jump_label.h \
    $(wildcard include/config/HAVE_ARCH_JUMP_LABEL_RELATIVE) \
  /kernel/include/linux/cleanup.h \
  /kernel/include/linux/err.h \
  /kernel/arch/arm64/include/generated/uapi/asm/errno.h \
  /kernel/include/uapi/asm-generic/errno.h \
  /kernel/include/uapi/asm-generic/errno-base.h \
  /kernel/include/linux/args.h \
  /kernel/arch/arm64/include/asm/jump_label.h \
  /kernel/arch/arm64/include/asm/insn.h \
  /kernel/include/linux/kmsan-checks.h \
    $(wildcard include/config/KMSAN) \
  /kernel/include/asm-generic/bitops/instrumented-atomic.h \
  /kernel/include/asm-generic/bitops/lock.h \
  /kernel/include/asm-generic/bitops/instrumented-lock.h \
  /kernel/include/asm-generic/bitops/non-atomic.h \
  /kernel/include/asm-generic/bitops/non-instrumented-non-atomic.h \
  /kernel/include/asm-generic/bitops/le.h \
  /kernel/include/asm-generic/bitops/ext2-atomic-setbit.h \
  /kernel/include/linux/kasan-enabled.h \
    $(wildcard include/config/ARCH_DEFER_KASAN) \
    $(wildcard include/config/KASAN) \
  /kernel/include/linux/static_key.h \
  /kernel/arch/arm64/include/asm/cputype.h \
  /kernel/arch/arm64/include/asm/sysreg.h \
    $(wildcard include/config/BROKEN_GAS_INST) \
    $(wildcard include/config/ARM64_PA_BITS_52) \
    $(wildcard include/config/ARM64_4K_PAGES) \
    $(wildcard include/config/ARM64_16K_PAGES) \
    $(wildcard include/config/ARM64_64K_PAGES) \
    $(wildcard include/config/AMPERE_ERRATUM_AC04_CPU_23) \
  /kernel/include/linux/kasan-tags.h \
  /kernel/arch/arm64/include/asm/gpr-num.h \
  /kernel/arch/arm64/include/generated/asm/sysreg-defs.h \
  /kernel/include/linux/bitfield.h \
  /kernel/arch/arm64/include/asm/mte-def.h \
  /kernel/include/linux/math64.h \
    $(wildcard include/config/ARCH_SUPPORTS_INT128) \
  /kernel/include/linux/math.h \
  /kernel/arch/arm64/include/generated/asm/div64.h \
  /kernel/include/asm-generic/div64.h \
    $(wildcard include/config/CC_OPTIMIZE_FOR_PERFORMANCE) \
  /kernel/include/vdso/math64.h \
  /kernel/include/linux/time64.h \
  /kernel/include/vdso/time64.h \
  /kernel/include/uapi/linux/time.h \
  /kernel/include/uapi/linux/time_types.h \
  /kernel/include/linux/time32.h \
  /kernel/include/linux/timex.h \
  /kernel/include/uapi/linux/timex.h \
  /kernel/arch/arm64/include/asm/timex.h \
  /kernel/arch/arm64/include/asm/arch_timer.h \
    $(wildcard include/config/ARM_ARCH_TIMER_OOL_WORKAROUND) \
  /kernel/arch/arm64/include/asm/hwcap.h \
  /kernel/arch/arm64/include/uapi/asm/hwcap.h \
  /kernel/arch/arm64/include/asm/cpufeature.h \
    $(wildcard include/config/ARM64_SW_TTBR0_PAN) \
    $(wildcard include/config/ARM64_DEBUG_PRIORITY_MASKING) \
    $(wildcard include/config/ARM64_BTI_KERNEL) \
    $(wildcard include/config/ARM64_PA_BITS) \
    $(wildcard include/config/ARM64_HW_AFDBM) \
    $(wildcard include/config/ARM64_AMU_EXTN) \
    $(wildcard include/config/ARM64_LPA2) \
  /kernel/include/linux/kernel.h \
    $(wildcard include/config/PREEMPT_VOLUNTARY_BUILD) \
    $(wildcard include/config/PREEMPT_DYNAMIC) \
    $(wildcard include/config/HAVE_PREEMPT_DYNAMIC_CALL) \
    $(wildcard include/config/HAVE_PREEMPT_DYNAMIC_KEY) \
    $(wildcard include/config/PREEMPT_) \
    $(wildcard include/config/DEBUG_ATOMIC_SLEEP) \
    $(wildcard include/config/MMU) \
    $(wildcard include/config/PROVE_LOCKING) \
  /kernel/include/linux/align.h \
  /kernel/include/vdso/align.h \
  /kernel/include/linux/array_size.h \
  /kernel/include/linux/kstrtox.h \
  /kernel/include/linux/log2.h \
    $(wildcard include/config/ARCH_HAS_ILOG2_U32) \
    $(wildcard include/config/ARCH_HAS_ILOG2_U64) \
  /kernel/include/linux/minmax.h \
  /kernel/include/linux/sprintf.h \
  /kernel/include/linux/static_call_types.h \
    $(wildcard include/config/HAVE_STATIC_CALL) \
  /kernel/include/linux/trace_printk.h \
  /kernel/include/linux/instruction_pointer.h \
  /kernel/include/linux/util_macros.h \
    $(wildcard include/config/FOO_SUSPEND) \
  /kernel/include/linux/wordpart.h \
  /kernel/include/linux/cpumask.h \
    $(wildcard include/config/FORCE_NR_CPUS) \
    $(wildcard include/config/HOTPLUG_CPU) \
    $(wildcard include/config/DEBUG_PER_CPU_MAPS) \
    $(wildcard include/config/CPUMASK_OFFSTACK) \
  /kernel/include/linux/bitmap.h \
  /kernel/include/linux/errno.h \
  /kernel/include/uapi/linux/errno.h \
  /kernel/include/linux/find.h \
  /kernel/include/linux/string.h \
    $(wildcard include/config/BINARY_PRINTF) \
  /kernel/include/uapi/linux/string.h \
  /kernel/arch/arm64/include/asm/string.h \
    $(wildcard include/config/ARCH_HAS_UACCESS_FLUSHCACHE) \
  /kernel/include/linux/fortify-string.h \
    $(wildcard include/config/CC_HAS_KASAN_MEMINTRINSIC_PREFIX) \
    $(wildcard include/config/GENERIC_ENTRY) \
  /kernel/include/linux/bitmap-str.h \
  /kernel/include/linux/cpumask_types.h \
  /kernel/include/linux/threads.h \
    $(wildcard include/config/BASE_SMALL) \
  /kernel/include/linux/gfp_types.h \
  /kernel/include/linux/numa.h \
    $(wildcard include/config/NUMA_KEEP_MEMINFO) \
    $(wildcard include/config/NUMA) \
    $(wildcard include/config/HAVE_ARCH_NODE_DEV_GROUP) \
  /kernel/include/linux/nodemask.h \
    $(wildcard include/config/HIGHMEM) \
  /kernel/include/linux/nodemask_types.h \
    $(wildcard include/config/NODES_SHIFT) \
  /kernel/include/linux/random.h \
    $(wildcard include/config/VMGENID) \
  /kernel/include/uapi/linux/random.h \
  /kernel/include/uapi/linux/ioctl.h \
  /kernel/arch/arm64/include/generated/uapi/asm/ioctl.h \
  /kernel/include/asm-generic/ioctl.h \
  /kernel/include/uapi/asm-generic/ioctl.h \
  /kernel/include/linux/irqnr.h \
  /kernel/include/uapi/linux/irqnr.h \
  /kernel/arch/arm64/include/asm/sparsemem.h \
  /kernel/arch/arm64/include/asm/pgtable-prot.h \
    $(wildcard include/config/HAVE_ARCH_USERFAULTFD_WP) \
  /kernel/arch/arm64/include/asm/memory.h \
    $(wildcard include/config/ARM64_VA_BITS) \
    $(wildcard include/config/KASAN_SHADOW_OFFSET) \
    $(wildcard include/config/RANDOMIZE_BASE) \
    $(wildcard include/config/DEBUG_VIRTUAL) \
    $(wildcard include/config/EFI) \
    $(wildcard include/config/ARM_GIC_V3_ITS) \
  /kernel/include/linux/sizes.h \
  /kernel/arch/arm64/include/asm/page-def.h \
  /kernel/include/vdso/page.h \
    $(wildcard include/config/PAGE_SHIFT) \
  /kernel/include/linux/mmdebug.h \
    $(wildcard include/config/DEBUG_VM) \
    $(wildcard include/config/DEBUG_VM_IRQSOFF) \
    $(wildcard include/config/DEBUG_VM_PGFLAGS) \
  /kernel/arch/arm64/include/asm/boot.h \
  /kernel/arch/arm64/include/asm/sections.h \
  /kernel/include/asm-generic/sections.h \
    $(wildcard include/config/HAVE_FUNCTION_DESCRIPTORS) \
  /kernel/include/asm-generic/memory_model.h \
    $(wildcard include/config/FLATMEM) \
    $(wildcard include/config/SPARSEMEM_VMEMMAP) \
    $(wildcard include/config/SPARSEMEM) \
  /kernel/include/linux/pfn.h \
  /kernel/arch/arm64/include/asm/pgtable-hwdef.h \
    $(wildcard include/config/PGTABLE_LEVELS) \
    $(wildcard include/config/ARM64_CONT_PTE_SHIFT) \
    $(wildcard include/config/ARM64_CONT_PMD_SHIFT) \
    $(wildcard include/config/ARM64_VA_BITS_52) \
  /kernel/arch/arm64/include/asm/pgtable-types.h \
  /kernel/include/asm-generic/pgtable-nop4d.h \
  /kernel/arch/arm64/include/asm/rsi.h \
  /kernel/arch/arm64/include/asm/rsi_cmds.h \
  /kernel/include/linux/arm-smccc.h \
    $(wildcard include/config/HAVE_ARM_SMCCC) \
    $(wildcard include/config/ARM) \
  /kernel/include/linux/uuid.h \
  /kernel/arch/arm64/include/asm/rsi_smc.h \
  /kernel/arch/arm64/include/generated/asm/kernel-hwcap.h \
  /kernel/include/linux/percpu.h \
    $(wildcard include/config/KMALLOC_PARTITION_CACHES) \
    $(wildcard include/config/PAGE_SIZE_4KB) \
    $(wildcard include/config/NEED_PER_CPU_PAGE_FIRST_CHUNK) \
    $(wildcard include/config/HAVE_SETUP_PER_CPU_AREA) \
  /kernel/include/linux/alloc_tag.h \
    $(wildcard include/config/MEM_ALLOC_PROFILING_DEBUG) \
    $(wildcard include/config/MEM_ALLOC_PROFILING) \
    $(wildcard include/config/ARCH_MODULE_NEEDS_WEAK_PER_CPU) \
    $(wildcard include/config/MEM_ALLOC_PROFILING_ENABLED_BY_DEFAULT) \
  /kernel/include/linux/codetag.h \
    $(wildcard include/config/CODE_TAGGING) \
  /kernel/include/linux/preempt.h \
    $(wildcard include/config/PREEMPT_RT) \
    $(wildcard include/config/PREEMPT_COUNT) \
    $(wildcard include/config/DEBUG_PREEMPT) \
    $(wildcard include/config/TRACE_PREEMPT_TOGGLE) \
    $(wildcard include/config/PREEMPTION) \
    $(wildcard include/config/PREEMPT_NOTIFIERS) \
    $(wildcard include/config/PREEMPT_NONE) \
    $(wildcard include/config/PREEMPT_VOLUNTARY) \
    $(wildcard include/config/PREEMPT) \
    $(wildcard include/config/PREEMPT_LAZY) \
  /kernel/arch/arm64/include/asm/preempt.h \
  /kernel/include/linux/thread_info.h \
    $(wildcard include/config/THREAD_INFO_IN_TASK) \
    $(wildcard include/config/ARCH_HAS_PREEMPT_LAZY) \
    $(wildcard include/config/HAVE_ARCH_WITHIN_STACK_FRAMES) \
    $(wildcard include/config/SH) \
  /kernel/include/linux/restart_block.h \
  /kernel/arch/arm64/include/asm/current.h \
  /kernel/arch/arm64/include/asm/thread_info.h \
    $(wildcard include/config/ARM64_MPAM) \
  /kernel/arch/arm64/include/asm/stack_pointer.h \
  /kernel/arch/arm64/include/asm/percpu.h \
  /kernel/include/asm-generic/percpu.h \
  /kernel/include/linux/percpu-defs.h \
    $(wildcard include/config/DEBUG_FORCE_WEAK_PER_CPU) \
    $(wildcard include/config/AMD_MEM_ENCRYPT) \
  /kernel/include/linux/smp.h \
    $(wildcard include/config/UP_LATE_INIT) \
    $(wildcard include/config/CSD_LOCK_WAIT_DEBUG) \
  /kernel/include/linux/smp_types.h \
  /kernel/include/linux/llist.h \
    $(wildcard include/config/ARCH_HAVE_NMI_SAFE_CMPXCHG) \
  /kernel/arch/arm64/include/asm/smp.h \
    $(wildcard include/config/ARM64_ACPI_PARKING_PROTOCOL) \
  /kernel/include/linux/irqflags.h \
    $(wildcard include/config/TRACE_IRQFLAGS) \
    $(wildcard include/config/IRQSOFF_TRACER) \
    $(wildcard include/config/PREEMPT_TRACER) \
    $(wildcard include/config/DEBUG_IRQFLAGS) \
    $(wildcard include/config/TRACE_IRQFLAGS_SUPPORT) \
  /kernel/include/linux/irqflags_types.h \
  /kernel/arch/arm64/include/asm/irqflags.h \
  /kernel/arch/arm64/include/asm/ptrace.h \
  /kernel/arch/arm64/include/uapi/asm/ptrace.h \
  /kernel/arch/arm64/include/uapi/asm/sve_context.h \
  /kernel/include/linux/irqchip/arm-gic-v3-prio.h \
  /kernel/arch/arm64/include/asm/stacktrace/frame.h \
  /kernel/include/linux/sched.h \
    $(wildcard include/config/VIRT_CPU_ACCOUNTING_NATIVE) \
    $(wildcard include/config/SCHED_INFO) \
    $(wildcard include/config/SCHEDSTATS) \
    $(wildcard include/config/SCHED_CORE) \
    $(wildcard include/config/FAIR_GROUP_SCHED) \
    $(wildcard include/config/RT_GROUP_SCHED) \
    $(wildcard include/config/RT_MUTEXES) \
    $(wildcard include/config/UCLAMP_TASK) \
    $(wildcard include/config/UCLAMP_BUCKETS_COUNT) \
    $(wildcard include/config/KMAP_LOCAL) \
    $(wildcard include/config/SCHED_CLASS_EXT) \
    $(wildcard include/config/CGROUP_SCHED) \
    $(wildcard include/config/CFS_BANDWIDTH) \
    $(wildcard include/config/BLK_DEV_IO_TRACE) \
    $(wildcard include/config/PREEMPT_RCU) \
    $(wildcard include/config/TASKS_RCU) \
    $(wildcard include/config/TASKS_TRACE_RCU) \
    $(wildcard include/config/TRIVIAL_PREEMPT_RCU) \
    $(wildcard include/config/MEMCG_V1) \
    $(wildcard include/config/LRU_GEN) \
    $(wildcard include/config/COMPAT_BRK) \
    $(wildcard include/config/CGROUPS) \
    $(wildcard include/config/BLK_CGROUP) \
    $(wildcard include/config/PSI) \
    $(wildcard include/config/PAGE_OWNER) \
    $(wildcard include/config/EVENTFD) \
    $(wildcard include/config/ARCH_HAS_CPU_PASID) \
    $(wildcard include/config/X86_BUS_LOCK_DETECT) \
    $(wildcard include/config/TASK_DELAY_ACCT) \
    $(wildcard include/config/STACKPROTECTOR) \
    $(wildcard include/config/ARCH_HAS_SCALED_CPUTIME) \
    $(wildcard include/config/VIRT_CPU_ACCOUNTING_GEN) \
    $(wildcard include/config/NO_HZ_FULL) \
    $(wildcard include/config/POSIX_CPUTIMERS) \
    $(wildcard include/config/POSIX_CPU_TIMERS_TASK_WORK) \
    $(wildcard include/config/KEYS) \
    $(wildcard include/config/SYSVIPC) \
    $(wildcard include/config/DETECT_HUNG_TASK) \
    $(wildcard include/config/IO_URING) \
    $(wildcard include/config/AUDIT) \
    $(wildcard include/config/AUDITSYSCALL) \
    $(wildcard include/config/DETECT_HUNG_TASK_BLOCKER) \
    $(wildcard include/config/UBSAN) \
    $(wildcard include/config/UBSAN_TRAP) \
    $(wildcard include/config/COMPACTION) \
    $(wildcard include/config/TASK_XACCT) \
    $(wildcard include/config/CPUSETS) \
    $(wildcard include/config/X86_CPU_RESCTRL) \
    $(wildcard include/config/PERF_EVENTS) \
    $(wildcard include/config/NUMA_BALANCING) \
    $(wildcard include/config/SCHED_CACHE) \
    $(wildcard include/config/ARCH_HAS_LAZY_MMU_MODE) \
    $(wildcard include/config/FAULT_INJECTION) \
    $(wildcard include/config/LATENCYTOP) \
    $(wildcard include/config/FUNCTION_GRAPH_TRACER) \
    $(wildcard include/config/MEMCG) \
    $(wildcard include/config/UPROBES) \
    $(wildcard include/config/BCACHE) \
    $(wildcard include/config/VMAP_STACK) \
    $(wildcard include/config/SECURITY) \
    $(wildcard include/config/BPF_SYSCALL) \
    $(wildcard include/config/KSTACK_ERASE) \
    $(wildcard include/config/KSTACK_ERASE_METRICS) \
    $(wildcard include/config/X86_MCE) \
    $(wildcard include/config/KRETPROBES) \
    $(wildcard include/config/RETHOOK) \
    $(wildcard include/config/ARCH_HAS_PARANOID_L1D_FLUSH) \
    $(wildcard include/config/RV) \
    $(wildcard include/config/RV_PER_TASK_MONITORS) \
    $(wildcard include/config/USER_EVENTS) \
    $(wildcard include/config/UNWIND_USER) \
    $(wildcard include/config/SCHED_PROXY_EXEC) \
    $(wildcard include/config/SCHED_MM_CID) \
  /kernel/include/uapi/linux/sched.h \
  /kernel/arch/arm64/include/asm/processor.h \
    $(wildcard include/config/KUSER_HELPERS) \
    $(wildcard include/config/ARM64_FORCE_52BIT) \
    $(wildcard include/config/HAVE_HW_BREAKPOINT) \
    $(wildcard include/config/ARM64_TAGGED_ADDR_ABI) \
  /kernel/include/vdso/processor.h \
  /kernel/arch/arm64/include/asm/vdso/processor.h \
  /kernel/arch/arm64/include/asm/hw_breakpoint.h \
    $(wildcard include/config/CPU_PM) \
  /kernel/arch/arm64/include/asm/virt.h \
    $(wildcard include/config/KVM) \
  /kernel/arch/arm64/include/asm/kasan.h \
  /kernel/arch/arm64/include/asm/mte-kasan.h \
  /kernel/arch/arm64/include/asm/pointer_auth.h \
  /kernel/include/uapi/linux/prctl.h \
  /kernel/arch/arm64/include/asm/spectre.h \
  /kernel/arch/arm64/include/asm/fpsimd.h \
  /kernel/arch/arm64/include/uapi/asm/sigcontext.h \
  /kernel/include/linux/futex_types.h \
    $(wildcard include/config/FUTEX) \
    $(wildcard include/config/FUTEX_PRIVATE_HASH) \
    $(wildcard include/config/FUTEX_ROBUST_UNLOCK) \
  /kernel/include/linux/mutex_types.h \
    $(wildcard include/config/MUTEX_SPIN_ON_OWNER) \
    $(wildcard include/config/DEBUG_MUTEXES) \
  /kernel/include/linux/osq_lock.h \
  /kernel/include/linux/spinlock_types.h \
  /kernel/include/linux/rwlock_types.h \
  /kernel/include/linux/pid_types.h \
  /kernel/include/linux/sem_types.h \
  /kernel/include/linux/shm.h \
  /kernel/arch/arm64/include/asm/page.h \
  /kernel/include/linux/personality.h \
  /kernel/include/uapi/linux/personality.h \
  /kernel/include/asm-generic/getorder.h \
  /kernel/arch/arm64/include/asm/shmparam.h \
  /kernel/include/asm-generic/shmparam.h \
  /kernel/include/linux/kmsan_types.h \
  /kernel/include/linux/plist_types.h \
  /kernel/include/linux/hrtimer_types.h \
  /kernel/include/linux/timerqueue_types.h \
  /kernel/include/linux/rbtree_types.h \
  /kernel/include/linux/timer_types.h \
  /kernel/include/linux/seccomp_types.h \
    $(wildcard include/config/SECCOMP) \
  /kernel/include/linux/refcount_types.h \
  /kernel/include/linux/resource.h \
  /kernel/include/uapi/linux/resource.h \
  /kernel/arch/arm64/include/generated/uapi/asm/resource.h \
  /kernel/include/asm-generic/resource.h \
  /kernel/include/uapi/asm-generic/resource.h \
  /kernel/include/linux/latencytop.h \
  /kernel/include/linux/sched/prio.h \
  /kernel/include/linux/sched/types.h \
  /kernel/include/linux/signal_types.h \
    $(wildcard include/config/OLD_SIGACTION) \
  /kernel/include/uapi/linux/signal.h \
  /kernel/arch/arm64/include/asm/signal.h \
  /kernel/arch/arm64/include/uapi/asm/signal.h \
  /kernel/include/asm-generic/signal.h \
  /kernel/include/uapi/asm-generic/signal.h \
  /kernel/include/uapi/asm-generic/signal-defs.h \
  /kernel/arch/arm64/include/generated/uapi/asm/siginfo.h \
  /kernel/include/uapi/asm-generic/siginfo.h \
  /kernel/include/linux/spinlock.h \
  /kernel/include/linux/bottom_half.h \
  /kernel/include/linux/lockdep.h \
    $(wildcard include/config/DEBUG_LOCKING_API_SELFTESTS) \
  /kernel/arch/arm64/include/generated/asm/mmiowb.h \
  /kernel/include/asm-generic/mmiowb.h \
    $(wildcard include/config/MMIOWB) \
  /kernel/arch/arm64/include/asm/spinlock.h \
  /kernel/arch/arm64/include/generated/asm/qspinlock.h \
  /kernel/include/asm-generic/qspinlock.h \
  /kernel/arch/arm64/include/generated/asm/qrwlock.h \
  /kernel/include/asm-generic/qrwlock.h \
  /kernel/include/linux/rwlock.h \
  /kernel/include/linux/spinlock_api_smp.h \
    $(wildcard include/config/INLINE_SPIN_LOCK) \
    $(wildcard include/config/INLINE_SPIN_LOCK_BH) \
    $(wildcard include/config/INLINE_SPIN_LOCK_IRQ) \
    $(wildcard include/config/INLINE_SPIN_LOCK_IRQSAVE) \
    $(wildcard include/config/INLINE_SPIN_TRYLOCK) \
    $(wildcard include/config/INLINE_SPIN_TRYLOCK_BH) \
    $(wildcard include/config/UNINLINE_SPIN_UNLOCK) \
    $(wildcard include/config/INLINE_SPIN_UNLOCK_BH) \
    $(wildcard include/config/INLINE_SPIN_UNLOCK_IRQ) \
    $(wildcard include/config/INLINE_SPIN_UNLOCK_IRQRESTORE) \
    $(wildcard include/config/GENERIC_LOCKBREAK) \
  /kernel/include/linux/rwlock_api_smp.h \
    $(wildcard include/config/INLINE_READ_LOCK) \
    $(wildcard include/config/INLINE_WRITE_LOCK) \
    $(wildcard include/config/INLINE_READ_LOCK_BH) \
    $(wildcard include/config/INLINE_WRITE_LOCK_BH) \
    $(wildcard include/config/INLINE_READ_LOCK_IRQ) \
    $(wildcard include/config/INLINE_WRITE_LOCK_IRQ) \
    $(wildcard include/config/INLINE_READ_LOCK_IRQSAVE) \
    $(wildcard include/config/INLINE_WRITE_LOCK_IRQSAVE) \
    $(wildcard include/config/INLINE_READ_TRYLOCK) \
    $(wildcard include/config/INLINE_WRITE_TRYLOCK) \
    $(wildcard include/config/INLINE_READ_UNLOCK) \
    $(wildcard include/config/INLINE_WRITE_UNLOCK) \
    $(wildcard include/config/INLINE_READ_UNLOCK_BH) \
    $(wildcard include/config/INLINE_WRITE_UNLOCK_BH) \
    $(wildcard include/config/INLINE_READ_UNLOCK_IRQ) \
    $(wildcard include/config/INLINE_WRITE_UNLOCK_IRQ) \
    $(wildcard include/config/INLINE_READ_UNLOCK_IRQRESTORE) \
    $(wildcard include/config/INLINE_WRITE_UNLOCK_IRQRESTORE) \
  /kernel/include/linux/syscall_user_dispatch_types.h \
  /kernel/include/linux/mm_types_task.h \
    $(wildcard include/config/ARCH_WANT_BATCHED_UNMAP_TLB_FLUSH) \
  /kernel/arch/arm64/include/asm/tlbbatch.h \
  /kernel/include/linux/netdevice_xmit.h \
    $(wildcard include/config/NET_ACT_MIRRED) \
    $(wildcard include/config/NET_EGRESS) \
    $(wildcard include/config/NF_DUP_NETDEV) \
  /kernel/include/linux/task_io_accounting.h \
    $(wildcard include/config/TASK_IO_ACCOUNTING) \
  /kernel/include/linux/posix-timers_types.h \
  /kernel/include/linux/rseq_types.h \
    $(wildcard include/config/RSEQ) \
    $(wildcard include/config/RSEQ_SLICE_EXTENSION) \
  /kernel/include/linux/irq_work_types.h \
  /kernel/include/linux/workqueue_types.h \
  /kernel/include/linux/seqlock_types.h \
  /kernel/include/linux/kcsan.h \
  /kernel/include/linux/rv.h \
    $(wildcard include/config/RV_LTL_MONITOR) \
    $(wildcard include/config/RV_HA_MONITOR) \
    $(wildcard include/config/RV_REACTORS) \
  /kernel/include/linux/uidgid_types.h \
  /kernel/include/linux/tracepoint-defs.h \
  /kernel/include/linux/unwind_deferred_types.h \
  /kernel/arch/arm64/include/generated/asm/kmap_size.h \
  /kernel/include/asm-generic/kmap_size.h \
    $(wildcard include/config/DEBUG_KMAP_LOCAL) \
  /kernel/include/generated/rq-offsets.h \
  /kernel/include/linux/sched/ext.h \
    $(wildcard include/config/EXT_GROUP_SCHED) \
  /kernel/include/clocksource/arm_arch_timer.h \
    $(wildcard include/config/ARM_ARCH_TIMER) \
  /kernel/include/linux/timecounter.h \
  /kernel/include/asm-generic/timex.h \
  /kernel/include/vdso/time32.h \
  /kernel/include/vdso/time.h \
  /kernel/arch/arm64/include/asm/compat.h \
  /kernel/include/asm-generic/compat.h \
    $(wildcard include/config/COMPAT_FOR_U64_ALIGNMENT) \
  /kernel/include/linux/sched/task_stack.h \
    $(wildcard include/config/STACK_GROWSUP) \
    $(wildcard include/config/DEBUG_STACK_USAGE) \
  /kernel/include/uapi/linux/magic.h \
  /kernel/include/linux/refcount.h \
  /kernel/include/linux/kasan.h \
    $(wildcard include/config/KASAN_STACK) \
    $(wildcard include/config/KASAN_VMALLOC) \
  /kernel/include/uapi/linux/stat.h \
  /kernel/include/linux/uidgid.h \
    $(wildcard include/config/MULTIUSER) \
    $(wildcard include/config/USER_NS) \
  /kernel/include/linux/highuid.h \
  /kernel/include/linux/buildid.h \
    $(wildcard include/config/VMCORE_INFO) \
  /kernel/include/linux/kmod.h \
  /kernel/include/linux/umh.h \
  /kernel/include/linux/gfp.h \
    $(wildcard include/config/ZONE_DMA) \
    $(wildcard include/config/ZONE_DMA32) \
    $(wildcard include/config/ZONE_DEVICE) \
    $(wildcard include/config/CONTIG_ALLOC) \
  /kernel/include/linux/mmzone.h \
    $(wildcard include/config/ARCH_FORCE_MAX_ORDER) \
    $(wildcard include/config/PAGE_BLOCK_MAX_ORDER) \
    $(wildcard include/config/HAVE_GIGANTIC_FOLIOS) \
    $(wildcard include/config/HUGETLB_PAGE) \
    $(wildcard include/config/HUGETLB_PAGE_OPTIMIZE_VMEMMAP) \
    $(wildcard include/config/CMA) \
    $(wildcard include/config/MEMORY_ISOLATION) \
    $(wildcard include/config/ZSMALLOC) \
    $(wildcard include/config/UNACCEPTED_MEMORY) \
    $(wildcard include/config/IOMMU_SUPPORT) \
    $(wildcard include/config/SWAP) \
    $(wildcard include/config/TRANSPARENT_HUGEPAGE) \
    $(wildcard include/config/LRU_GEN_STATS) \
    $(wildcard include/config/LRU_GEN_WALKS_MMU) \
    $(wildcard include/config/MEMORY_FAILURE) \
    $(wildcard include/config/PAGE_EXTENSION) \
    $(wildcard include/config/DEFERRED_STRUCT_PAGE_INIT) \
    $(wildcard include/config/HAVE_MEMORYLESS_NODES) \
    $(wildcard include/config/SPARSEMEM_EXTREME) \
    $(wildcard include/config/SPARSEMEM_VMEMMAP_PREINIT) \
    $(wildcard include/config/HAVE_ARCH_PFN_VALID) \
  /kernel/include/linux/list_nulls.h \
  /kernel/include/linux/wait.h \
  /kernel/include/linux/seqlock.h \
    $(wildcard include/config/CC_IS_GCC) \
    $(wildcard include/config/GCC_VERSION) \
    $(wildcard include/config/UBSAN_ALIGNMENT) \
  /kernel/include/linux/mutex.h \
  /kernel/include/linux/debug_locks.h \
  /kernel/include/linux/pageblock-flags.h \
    $(wildcard include/config/HUGETLB_PAGE_SIZE_VARIABLE) \
  /kernel/include/linux/page-flags-layout.h \
  /kernel/include/generated/bounds.h \
  /kernel/include/linux/mm_types.h \
    $(wildcard include/config/HAVE_ALIGNED_STRUCT_PAGE) \
    $(wildcard include/config/SLAB_OBJ_EXT) \
    $(wildcard include/config/HUGETLB_PMD_PAGE_TABLE_SHARING) \
    $(wildcard include/config/SLAB_FREELIST_HARDENED) \
    $(wildcard include/config/USERFAULTFD) \
    $(wildcard include/config/ANON_VMA_NAME) \
    $(wildcard include/config/PER_VMA_LOCK) \
    $(wildcard include/config/HAVE_ARCH_COMPAT_MMAP_BASES) \
    $(wildcard include/config/MEMBARRIER) \
    $(wildcard include/config/ARCH_HAS_ELF_CORE_EFLAGS) \
    $(wildcard include/config/AIO) \
    $(wildcard include/config/MMU_NOTIFIER) \
    $(wildcard include/config/SPLIT_PMD_PTLOCKS) \
    $(wildcard include/config/IOMMU_MM_DATA) \
    $(wildcard include/config/KSM) \
    $(wildcard include/config/MM_ID) \
    $(wildcard include/config/CORE_DUMP_DEFAULT_ELF_HEADERS) \
  /kernel/include/linux/auxvec.h \
  /kernel/include/uapi/linux/auxvec.h \
  /kernel/arch/arm64/include/uapi/asm/auxvec.h \
  /kernel/include/linux/kref.h \
  /kernel/include/linux/rbtree.h \
  /kernel/include/linux/rcupdate.h \
    $(wildcard include/config/TINY_RCU) \
    $(wildcard include/config/RCU_STRICT_GRACE_PERIOD) \
    $(wildcard include/config/RCU_LAZY) \
    $(wildcard include/config/RCU_STALL_COMMON) \
    $(wildcard include/config/VIRT_XFER_TO_GUEST_WORK) \
    $(wildcard include/config/RCU_NOCB_CPU) \
    $(wildcard include/config/TASKS_RCU_GENERIC) \
    $(wildcard include/config/TASKS_RUDE_RCU) \
    $(wildcard include/config/TREE_RCU) \
    $(wildcard include/config/DEBUG_OBJECTS_RCU_HEAD) \
    $(wildcard include/config/PROVE_RCU) \
    $(wildcard include/config/ARCH_WEAK_RELEASE_ACQUIRE) \
  /kernel/include/linux/context_tracking_irq.h \
    $(wildcard include/config/CONTEXT_TRACKING_IDLE) \
  /kernel/include/linux/rcutree.h \
  /kernel/include/linux/maple_tree.h \
    $(wildcard include/config/MAPLE_RCU_DISABLED) \
    $(wildcard include/config/DEBUG_MAPLE_TREE) \
  /kernel/include/linux/rwsem.h \
    $(wildcard include/config/RWSEM_SPIN_ON_OWNER) \
    $(wildcard include/config/DEBUG_RWSEMS) \
  /kernel/include/linux/completion.h \
  /kernel/include/linux/swait.h \
  /kernel/include/linux/uprobes.h \
  /kernel/include/linux/timer.h \
    $(wildcard include/config/DEBUG_OBJECTS_TIMERS) \
    $(wildcard include/config/NO_HZ_COMMON) \
  /kernel/include/linux/ktime.h \
  /kernel/include/linux/jiffies.h \
  /kernel/include/vdso/jiffies.h \
  /kernel/include/generated/timeconst.h \
  /kernel/include/vdso/ktime.h \
  /kernel/include/linux/timekeeping.h \
    $(wildcard include/config/POSIX_AUX_CLOCKS) \
    $(wildcard include/config/GENERIC_CMOS_UPDATE) \
  /kernel/include/linux/clocksource_ids.h \
  /kernel/include/linux/debugobjects.h \
    $(wildcard include/config/DEBUG_OBJECTS) \
    $(wildcard include/config/DEBUG_OBJECTS_FREE) \
  /kernel/arch/arm64/include/asm/uprobes.h \
  /kernel/arch/arm64/include/asm/debug-monitors.h \
  /kernel/arch/arm64/include/asm/esr.h \
  /kernel/arch/arm64/include/asm/probes.h \
  /kernel/include/linux/workqueue.h \
    $(wildcard include/config/DEBUG_OBJECTS_WORK) \
    $(wildcard include/config/FREEZER) \
    $(wildcard include/config/WQ_WATCHDOG) \
  /kernel/include/linux/percpu_counter.h \
  /kernel/arch/arm64/include/asm/mmu.h \
    $(wildcard include/config/ARM64_E0PD) \
  /kernel/include/linux/page-flags.h \
    $(wildcard include/config/PAGE_IDLE_FLAG) \
    $(wildcard include/config/ARCH_USES_PG_ARCH_2) \
    $(wildcard include/config/ARCH_USES_PG_ARCH_3) \
    $(wildcard include/config/MIGRATION) \
    $(wildcard include/config/DEBUG_KMAP_LOCAL_FORCE_MAP) \
  /kernel/include/linux/local_lock.h \
  /kernel/include/linux/local_lock_internal.h \
  /kernel/include/linux/zswap.h \
    $(wildcard include/config/ZSWAP) \
  /kernel/include/linux/memory_hotplug.h \
    $(wildcard include/config/ARCH_HAS_ADD_PAGES) \
    $(wildcard include/config/MEMORY_HOTREMOVE) \
  /kernel/include/linux/notifier.h \
  /kernel/include/linux/srcu.h \
    $(wildcard include/config/TINY_SRCU) \
    $(wildcard include/config/NEED_SRCU_NMI_SAFE) \
  /kernel/include/linux/rcu_segcblist.h \
  /kernel/include/linux/srcutree.h \
  /kernel/include/linux/rcu_node_tree.h \
    $(wildcard include/config/RCU_FANOUT) \
    $(wildcard include/config/RCU_FANOUT_LEAF) \
  /kernel/arch/arm64/include/generated/asm/mmzone.h \
  /kernel/include/asm-generic/mmzone.h \
  /kernel/include/linux/topology.h \
    $(wildcard include/config/USE_PERCPU_NUMA_NODE_ID) \
    $(wildcard include/config/SCHED_SMT) \
    $(wildcard include/config/GENERIC_ARCH_TOPOLOGY) \
  /kernel/include/linux/arch_topology.h \
  /kernel/arch/arm64/include/asm/topology.h \
  /kernel/arch/arm64/include/asm/numa.h \
  /kernel/include/asm-generic/numa.h \
    $(wildcard include/config/NUMA_EMU) \
  /kernel/include/asm-generic/topology.h \
  /kernel/include/linux/sysctl.h \
    $(wildcard include/config/SYSCTL) \
  /kernel/include/uapi/linux/sysctl.h \
  /kernel/include/linux/elf.h \
    $(wildcard include/config/ARCH_HAVE_EXTRA_ELF_NOTES) \
    $(wildcard include/config/ARCH_USE_GNU_PROPERTY) \
    $(wildcard include/config/ARCH_HAVE_ELF_PROT) \
  /kernel/arch/arm64/include/asm/elf.h \
    $(wildcard include/config/COMPAT_VDSO) \
  /kernel/arch/arm64/include/generated/asm/user.h \
  /kernel/include/asm-generic/user.h \
  /kernel/include/uapi/linux/elf.h \
  /kernel/include/uapi/linux/elf-em.h \
  /kernel/include/linux/fs.h \
    $(wildcard include/config/FANOTIFY_ACCESS_PERMISSIONS) \
    $(wildcard include/config/FS_POSIX_ACL) \
    $(wildcard include/config/CGROUP_WRITEBACK) \
    $(wildcard include/config/IMA) \
    $(wildcard include/config/FILE_LOCKING) \
    $(wildcard include/config/FSNOTIFY) \
    $(wildcard include/config/EPOLL) \
    $(wildcard include/config/FS_DAX) \
    $(wildcard include/config/BLOCK) \
    $(wildcard include/config/UNICODE) \
  /kernel/include/linux/fs/super.h \
  /kernel/include/linux/fs/super_types.h \
    $(wildcard include/config/QUOTA) \
    $(wildcard include/config/FS_ENCRYPTION) \
    $(wildcard include/config/FS_VERITY) \
  /kernel/include/linux/fs_dirent.h \
  /kernel/include/linux/errseq.h \
  /kernel/include/linux/list_lru.h \
  /kernel/include/linux/shrinker.h \
    $(wildcard include/config/SHRINKER_DEBUG) \
  /kernel/include/linux/xarray.h \
    $(wildcard include/config/XARRAY_MULTI) \
  /kernel/include/linux/sched/mm.h \
    $(wildcard include/config/MMU_LAZY_TLB_REFCOUNT) \
    $(wildcard include/config/ARCH_HAS_MEMBARRIER_CALLBACKS) \
    $(wildcard include/config/ARCH_HAS_SYNC_CORE_BEFORE_USERMODE) \
  /kernel/include/linux/sync_core.h \
    $(wildcard include/config/ARCH_HAS_PREPARE_SYNC_CORE_CMD) \
  /kernel/include/linux/sched/coredump.h \
  /kernel/include/linux/list_bl.h \
  /kernel/include/linux/bit_spinlock.h \
  /kernel/include/linux/percpu-rwsem.h \
  /kernel/include/linux/rcuwait.h \
  /kernel/include/linux/sched/signal.h \
    $(wildcard include/config/SCHED_AUTOGROUP) \
    $(wildcard include/config/BSD_PROCESS_ACCT) \
    $(wildcard include/config/TASKSTATS) \
  /kernel/include/linux/rculist.h \
    $(wildcard include/config/PROVE_RCU_LIST) \
  /kernel/include/linux/signal.h \
    $(wildcard include/config/DYNAMIC_SIGFRAME) \
    $(wildcard include/config/PROC_FS) \
  /kernel/include/linux/sched/jobctl.h \
  /kernel/include/linux/sched/task.h \
    $(wildcard include/config/HAVE_EXIT_THREAD) \
    $(wildcard include/config/ARCH_WANTS_DYNAMIC_TASK_STRUCT) \
    $(wildcard include/config/HAVE_ARCH_THREAD_STRUCT_WHITELIST) \
  /kernel/include/linux/uaccess.h \
    $(wildcard include/config/ARCH_HAS_SUBPAGE_FAULTS) \
    $(wildcard include/config/ARCH_MEMORY_ORDER_TSO) \
    $(wildcard include/config/HARDENED_USERCOPY) \
  /kernel/include/linux/fault-inject-usercopy.h \
    $(wildcard include/config/FAULT_INJECTION_USERCOPY) \
  /kernel/include/linux/nospec.h \
  /kernel/include/linux/ucopysize.h \
    $(wildcard include/config/HARDENED_USERCOPY_DEFAULT_ON) \
  /kernel/arch/arm64/include/asm/uaccess.h \
    $(wildcard include/config/CC_HAS_ASM_GOTO_OUTPUT) \
  /kernel/arch/arm64/include/asm/kernel-pgtable.h \
    $(wildcard include/config/RELOCATABLE) \
  /kernel/arch/arm64/include/asm/asm-extable.h \
  /kernel/arch/arm64/include/asm/mte.h \
  /kernel/arch/arm64/include/asm/extable.h \
    $(wildcard include/config/BPF_JIT) \
  /kernel/include/asm-generic/access_ok.h \
    $(wildcard include/config/ALTERNATE_USER_ADDRESS_SPACE) \
  /kernel/include/linux/cred.h \
  /kernel/include/linux/capability.h \
  /kernel/include/uapi/linux/capability.h \
  /kernel/include/linux/key.h \
    $(wildcard include/config/KEY_NOTIFICATIONS) \
    $(wildcard include/config/NET) \
  /kernel/include/linux/assoc_array.h \
    $(wildcard include/config/ASSOCIATIVE_ARRAY) \
  /kernel/include/linux/sched/user.h \
    $(wildcard include/config/VFIO_PCI_ZDEV_KVM) \
    $(wildcard include/config/IOMMUFD) \
    $(wildcard include/config/SECRETMEM) \
    $(wildcard include/config/WATCH_QUEUE) \
  /kernel/include/linux/ratelimit.h \
  /kernel/include/linux/pid.h \
  /kernel/include/linux/rhashtable-types.h \
  /kernel/include/linux/posix-timers.h \
  /kernel/include/linux/alarmtimer.h \
    $(wildcard include/config/RTC_CLASS) \
  /kernel/include/linux/hrtimer.h \
    $(wildcard include/config/HIGH_RES_TIMERS) \
    $(wildcard include/config/TIME_LOW_RES) \
    $(wildcard include/config/TIMERFD) \
  /kernel/include/linux/hrtimer_defs.h \
  /kernel/include/linux/timerqueue.h \
  /kernel/include/linux/hrtimer_rearm.h \
    $(wildcard include/config/HRTIMER_REARM_DEFERRED) \
  /kernel/include/linux/rcuref.h \
  /kernel/include/linux/rcu_sync.h \
  /kernel/include/linux/quota.h \
    $(wildcard include/config/QUOTA_NETLINK_INTERFACE) \
  /kernel/include/uapi/linux/dqblk_xfs.h \
  /kernel/include/linux/dqblk_v1.h \
  /kernel/include/linux/dqblk_v2.h \
  /kernel/include/linux/dqblk_qtree.h \
  /kernel/include/linux/projid.h \
  /kernel/include/uapi/linux/quota.h \
  /kernel/include/linux/unicode.h \
  /kernel/include/linux/dcache.h \
  /kernel/include/linux/rculist_bl.h \
  /kernel/include/linux/lockref.h \
    $(wildcard include/config/ARCH_USE_CMPXCHG_LOCKREF) \
  /kernel/include/linux/stringhash.h \
    $(wildcard include/config/DCACHE_WORD_ACCESS) \
  /kernel/include/linux/hash.h \
    $(wildcard include/config/HAVE_ARCH_HASH) \
  /kernel/include/linux/vfsdebug.h \
    $(wildcard include/config/DEBUG_VFS) \
  /kernel/include/linux/wait_bit.h \
  /kernel/include/linux/kdev_t.h \
  /kernel/include/uapi/linux/kdev_t.h \
  /kernel/include/linux/path.h \
  /kernel/include/linux/radix-tree.h \
  /kernel/include/linux/semaphore.h \
  /kernel/include/linux/fcntl.h \
    $(wildcard include/config/ARCH_32BIT_OFF_T) \
  /kernel/include/uapi/linux/fcntl.h \
  /kernel/arch/arm64/include/uapi/asm/fcntl.h \
  /kernel/include/uapi/asm-generic/fcntl.h \
  /kernel/include/uapi/linux/openat2.h \
  /kernel/include/linux/migrate_mode.h \
  /kernel/include/linux/delayed_call.h \
  /kernel/include/linux/ioprio.h \
  /kernel/include/linux/sched/rt.h \
  /kernel/include/linux/iocontext.h \
    $(wildcard include/config/BLK_ICQ) \
  /kernel/include/uapi/linux/ioprio.h \
  /kernel/include/linux/mount.h \
  /kernel/include/linux/mnt_idmapping.h \
  /kernel/include/linux/slab.h \
    $(wildcard include/config/FAILSLAB) \
    $(wildcard include/config/KFENCE) \
    $(wildcard include/config/SLUB_TINY) \
    $(wildcard include/config/SLUB_DEBUG) \
    $(wildcard include/config/KMALLOC_PARTITION_RANDOM) \
    $(wildcard include/config/KMALLOC_PARTITION_TYPED) \
    $(wildcard include/config/SLAB_BUCKETS) \
    $(wildcard include/config/KVFREE_RCU_BATCHED) \
  /kernel/include/linux/percpu-refcount.h \
  /kernel/include/linux/rw_hint.h \
  /kernel/include/linux/file_ref.h \
  /kernel/include/uapi/linux/fs.h \
  /kernel/include/linux/kobject.h \
    $(wildcard include/config/UEVENT_HELPER) \
    $(wildcard include/config/DEBUG_KOBJECT_RELEASE) \
  /kernel/include/linux/sysfs.h \
  /kernel/include/linux/kernfs.h \
    $(wildcard include/config/KERNFS) \
  /kernel/include/linux/idr.h \
  /kernel/include/linux/kobject_ns.h \
  /kernel/include/linux/moduleparam.h \
    $(wildcard include/config/ALPHA) \
    $(wildcard include/config/PPC64) \
  /kernel/include/linux/rbtree_latch.h \
  /kernel/include/linux/error-injection.h \
  /kernel/include/asm-generic/error-injection.h \
  /kernel/arch/arm64/include/asm/module.h \
  /kernel/include/asm-generic/module.h \
    $(wildcard include/config/HAVE_MOD_ARCH_SPECIFIC) \
  /kernel/include/linux/kthread.h \
  /kernel/include/linux/delay.h \
  /kernel/arch/arm64/include/generated/asm/delay.h \
  /kernel/include/asm-generic/delay.h \
  /kernel/include/linux/io.h \
    $(wildcard include/config/HAS_IOPORT_MAP) \
    $(wildcard include/config/PCI) \
    $(wildcard include/config/STRICT_DEVMEM) \
  /kernel/arch/arm64/include/asm/io.h \
  /kernel/include/linux/pgtable.h \
    $(wildcard include/config/HIGHPTE) \
    $(wildcard include/config/ARCH_HAS_NONLEAF_PMD_YOUNG) \
    $(wildcard include/config/ARCH_HAS_HW_PTE_YOUNG) \
    $(wildcard include/config/GUP_GET_PXX_LOW_HIGH) \
    $(wildcard include/config/ARCH_WANT_PMD_MKWRITE) \
    $(wildcard include/config/HAVE_ARCH_TRANSPARENT_HUGEPAGE_PUD) \
    $(wildcard include/config/MEM_SOFT_DIRTY) \
    $(wildcard include/config/HAVE_ARCH_SOFT_DIRTY) \
    $(wildcard include/config/ARCH_ENABLE_THP_MIGRATION) \
    $(wildcard include/config/HAVE_ARCH_HUGE_VMAP) \
    $(wildcard include/config/X86_ESPFIX64) \
  /kernel/arch/arm64/include/asm/pgtable.h \
    $(wildcard include/config/ARCH_SUPPORTS_PMD_PFNMAP) \
    $(wildcard include/config/PAGE_TABLE_CHECK) \
    $(wildcard include/config/ARM64_CONTPTE) \
  /kernel/arch/arm64/include/asm/proc-fns.h \
  /kernel/arch/arm64/include/asm/tlbflush.h \
  /kernel/include/linux/mmu_notifier.h \
  /kernel/include/linux/mmap_lock.h \
  /kernel/include/linux/interval_tree.h \
  /kernel/arch/arm64/include/asm/fixmap.h \
    $(wildcard include/config/ACPI_APEI_GHES) \
    $(wildcard include/config/ARM_SDE_INTERFACE) \
  /kernel/include/asm-generic/fixmap.h \
  /kernel/arch/arm64/include/asm/por.h \
  /kernel/include/linux/page_table_check.h \
  /kernel/include/asm-generic/pgtable_uffd.h \
    $(wildcard include/config/PTE_MARKER_UFFD_WP) \
  /kernel/arch/arm64/include/generated/asm/early_ioremap.h \
  /kernel/include/asm-generic/early_ioremap.h \
    $(wildcard include/config/GENERIC_EARLY_IOREMAP) \
  /kernel/include/asm-generic/io.h \
    $(wildcard include/config/GENERIC_IOMAP) \
    $(wildcard include/config/TRACE_MMIO_ACCESS) \
    $(wildcard include/config/HAS_IOPORT) \
    $(wildcard include/config/GENERIC_IOREMAP) \
  /kernel/include/asm-generic/pci_iomap.h \
    $(wildcard include/config/NO_GENERIC_PCI_IOPORT_MAP) \
    $(wildcard include/config/GENERIC_PCI_IOMAP) \
  /kernel/include/linux/logic_pio.h \
    $(wildcard include/config/INDIRECT_PIO) \
  /kernel/include/linux/fwnode.h \

h13poll.o: $(deps_h13poll.o)

$(deps_h13poll.o):
