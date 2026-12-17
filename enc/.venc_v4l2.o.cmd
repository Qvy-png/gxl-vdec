savedcmd_enc/venc_v4l2.o := aarch64-linux-gnu-gcc -Wp,-MMD,enc/.venc_v4l2.o.d -nostdinc -I/k/arch/arm64/include -I/k/arch/arm64/include/generated -I/k/include -I/k/include -I/k/arch/arm64/include/uapi -I/k/arch/arm64/include/generated/uapi -I/k/include/uapi -I/k/include/generated/uapi -include /k/include/linux/compiler-version.h -include /k/include/linux/kconfig.h -include /k/include/linux/compiler_types.h -D__KERNEL__ -mlittle-endian -DCC_USING_PATCHABLE_FUNCTION_ENTRY -DKASAN_SHADOW_SCALE_SHIFT= -fshort-wchar -funsigned-char -fno-common -fno-PIE -fno-strict-aliasing -std=gnu11 -fms-extensions -mgeneral-regs-only -DCONFIG_CC_HAS_K_CONSTRAINT=1 -Wno-psabi -mabi=lp64 -fno-asynchronous-unwind-tables -fno-unwind-tables -mbranch-protection=pac-ret -Wa,-march=armv8.5-a -DARM64_ASM_ARCH='"armv8.5-a"' -DKASAN_SHADOW_SCALE_SHIFT= -fno-delete-null-pointer-checks -O2 -fno-allow-store-data-races -fstack-protector-strong -fno-omit-frame-pointer -fno-optimize-sibling-calls -ftrivial-auto-var-init=zero -fno-stack-clash-protection -fpatchable-function-entry=4,2 -fmin-function-alignment=8 -fstrict-flex-arrays=3 -fno-strict-overflow -fno-stack-check -fconserve-stack -fno-builtin-wcslen -Wall -Wextra -Wundef -Werror=implicit-function-declaration -Werror=implicit-int -Werror=return-type -Werror=strict-prototypes -Wno-format-security -Wno-trigraphs -Wno-frame-address -Wno-address-of-packed-member -Wmissing-declarations -Wmissing-prototypes -Wframe-larger-than=1024 -Wno-main -Wno-type-limits -Wno-dangling-pointer -Wvla-larger-than=1 -Wno-pointer-sign -Wcast-function-type -Wno-array-bounds -Wno-stringop-overflow -Wno-alloc-size-larger-than -Wimplicit-fallthrough=5 -Werror=date-time -Werror=incompatible-pointer-types -Werror=designated-init -Wenum-conversion -Wunused -Wno-unused-but-set-variable -Wno-unused-const-variable -Wno-packed-not-aligned -Wno-format-overflow -Wno-format-truncation -Wno-stringop-truncation -Wno-override-init -Wno-missing-field-initializers -Wno-shift-negative-value -Wno-maybe-uninitialized -Wno-sign-compare -Wno-unused-parameter -g -gdwarf-5 -mstack-protector-guard=sysreg -mstack-protector-guard-reg=sp_el0 -mstack-protector-guard-offset=1376  -DMODULE  -DKBUILD_BASENAME='"venc_v4l2"' -DKBUILD_MODNAME='"meson_hcodec"' -D__KBUILD_MODNAME=meson_hcodec -c -o enc/venc_v4l2.o enc/venc_v4l2.c  

source_enc/venc_v4l2.o := enc/venc_v4l2.c

deps_enc/venc_v4l2.o := \
  /k/include/linux/compiler-version.h \
    $(wildcard include/config/CC_VERSION_TEXT) \
  /k/include/linux/kconfig.h \
    $(wildcard include/config/CPU_BIG_ENDIAN) \
    $(wildcard include/config/BOOGER) \
    $(wildcard include/config/FOO) \
  /k/include/linux/compiler_types.h \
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
  /k/include/linux/compiler-context-analysis.h \
  /k/include/linux/compiler_attributes.h \
  /k/include/linux/compiler-gcc.h \
    $(wildcard include/config/ARCH_USE_BUILTIN_BSWAP) \
    $(wildcard include/config/SHADOW_CALL_STACK) \
    $(wildcard include/config/KCOV) \
    $(wildcard include/config/CC_HAS_TYPEOF_UNQUAL) \
  /k/arch/arm64/include/asm/compiler.h \
    $(wildcard include/config/ARM64_PTR_AUTH_KERNEL) \
    $(wildcard include/config/ARM64_PTR_AUTH) \
    $(wildcard include/config/BUILTIN_RETURN_ADDRESS_STRIPS_PAC) \
  /k/arch/arm64/include/generated/asm/percpu_types.h \
  /k/include/asm-generic/percpu_types.h \
  /k/include/linux/module.h \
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
  /k/include/linux/list.h \
    $(wildcard include/config/LIST_HARDENED) \
    $(wildcard include/config/DEBUG_LIST) \
  /k/include/linux/container_of.h \
  /k/include/linux/build_bug.h \
  /k/include/linux/compiler.h \
    $(wildcard include/config/TRACE_BRANCH_PROFILING) \
    $(wildcard include/config/PROFILE_ALL_BRANCHES) \
    $(wildcard include/config/OBJTOOL) \
  /k/arch/arm64/include/asm/rwonce.h \
    $(wildcard include/config/LTO) \
  /k/include/asm-generic/rwonce.h \
  /k/include/linux/kasan-checks.h \
    $(wildcard include/config/KASAN_GENERIC) \
    $(wildcard include/config/KASAN_SW_TAGS) \
  /k/include/linux/types.h \
    $(wildcard include/config/HAVE_UID16) \
    $(wildcard include/config/UID16) \
    $(wildcard include/config/ARCH_DMA_ADDR_T_64BIT) \
    $(wildcard include/config/PHYS_ADDR_T_64BIT) \
    $(wildcard include/config/64BIT) \
    $(wildcard include/config/ARCH_32BIT_USTAT_F_TINODE) \
  /k/include/uapi/linux/types.h \
  /k/arch/arm64/include/generated/uapi/asm/types.h \
  /k/include/uapi/asm-generic/types.h \
  /k/include/asm-generic/int-ll64.h \
  /k/include/uapi/asm-generic/int-ll64.h \
  /k/arch/arm64/include/uapi/asm/bitsperlong.h \
  /k/include/asm-generic/bitsperlong.h \
  /k/include/uapi/asm-generic/bitsperlong.h \
  /k/include/uapi/linux/posix_types.h \
  /k/include/linux/stddef.h \
  /k/include/uapi/linux/stddef.h \
  /k/arch/arm64/include/uapi/asm/posix_types.h \
  /k/include/uapi/asm-generic/posix_types.h \
  /k/include/linux/kcsan-checks.h \
    $(wildcard include/config/KCSAN_WEAK_MEMORY) \
    $(wildcard include/config/KCSAN_IGNORE_ATOMICS) \
  /k/include/linux/poison.h \
    $(wildcard include/config/ILLEGAL_POINTER_VALUE) \
  /k/include/linux/const.h \
  /k/include/vdso/const.h \
  /k/include/uapi/linux/const.h \
  /k/arch/arm64/include/asm/barrier.h \
    $(wildcard include/config/ARM64_PSEUDO_NMI) \
  /k/arch/arm64/include/asm/alternative-macros.h \
  /k/include/vdso/bits.h \
  /k/arch/arm64/include/asm/cpucaps.h \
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
  /k/arch/arm64/include/generated/asm/cpucap-defs.h \
  /k/arch/arm64/include/asm/insn-def.h \
  /k/arch/arm64/include/asm/brk-imm.h \
  /k/include/linux/stringify.h \
  /k/include/asm-generic/barrier.h \
  /k/include/linux/stat.h \
  /k/arch/arm64/include/asm/stat.h \
    $(wildcard include/config/COMPAT) \
  /k/arch/arm64/include/generated/uapi/asm/stat.h \
  /k/include/uapi/asm-generic/stat.h \
  /k/include/linux/time.h \
    $(wildcard include/config/POSIX_TIMERS) \
  /k/include/linux/cache.h \
    $(wildcard include/config/ARCH_HAS_CACHE_LINE_SIZE) \
  /k/include/uapi/linux/kernel.h \
  /k/include/uapi/linux/sysinfo.h \
  /k/include/vdso/cache.h \
  /k/arch/arm64/include/asm/cache.h \
    $(wildcard include/config/KASAN_HW_TAGS) \
  /k/include/linux/bitops.h \
  /k/include/linux/bits.h \
  /k/include/uapi/linux/bits.h \
  /k/include/linux/overflow.h \
  /k/include/linux/limits.h \
  /k/include/uapi/linux/limits.h \
  /k/include/vdso/limits.h \
  /k/include/linux/typecheck.h \
  /k/include/asm-generic/bitops/generic-non-atomic.h \
  /k/arch/arm64/include/asm/bitops.h \
  /k/include/asm-generic/bitops/builtin-__ffs.h \
  /k/include/asm-generic/bitops/builtin-ffs.h \
  /k/include/asm-generic/bitops/builtin-__fls.h \
  /k/include/asm-generic/bitops/builtin-fls.h \
  /k/include/asm-generic/bitops/ffz.h \
  /k/include/asm-generic/bitops/fls64.h \
  /k/include/asm-generic/bitops/sched.h \
  /k/include/asm-generic/bitops/hweight.h \
  /k/include/asm-generic/bitops/arch_hweight.h \
  /k/include/asm-generic/bitops/const_hweight.h \
  /k/include/asm-generic/bitops/atomic.h \
  /k/include/linux/atomic.h \
  /k/arch/arm64/include/asm/atomic.h \
  /k/arch/arm64/include/asm/cmpxchg.h \
  /k/arch/arm64/include/asm/lse.h \
  /k/arch/arm64/include/asm/atomic_ll_sc.h \
    $(wildcard include/config/CC_HAS_K_CONSTRAINT) \
  /k/include/linux/export.h \
    $(wildcard include/config/MODVERSIONS) \
    $(wildcard include/config/GENDWARFKSYMS) \
  /k/include/linux/linkage.h \
    $(wildcard include/config/ARCH_USE_SYM_ANNOTATIONS) \
  /k/arch/arm64/include/asm/linkage.h \
  /k/arch/arm64/include/asm/alternative.h \
  /k/include/linux/init.h \
    $(wildcard include/config/MEMORY_HOTPLUG) \
    $(wildcard include/config/HAVE_ARCH_PREL32_RELOCATIONS) \
  /k/arch/arm64/include/asm/atomic_lse.h \
  /k/include/linux/atomic/atomic-arch-fallback.h \
    $(wildcard include/config/GENERIC_ATOMIC64) \
  /k/include/linux/atomic/atomic-long.h \
  /k/include/linux/atomic/atomic-instrumented.h \
  /k/include/linux/instrumented.h \
    $(wildcard include/config/DEBUG_ATOMIC) \
    $(wildcard include/config/DEBUG_ATOMIC_LARGEST_ALIGN) \
  /k/include/linux/bug.h \
    $(wildcard include/config/PRINTK) \
    $(wildcard include/config/BUG_ON_DATA_CORRUPTION) \
  /k/arch/arm64/include/asm/bug.h \
  /k/arch/arm64/include/asm/asm-bug.h \
    $(wildcard include/config/DEBUG_BUGVERBOSE) \
  /k/include/asm-generic/bug.h \
    $(wildcard include/config/DEBUG_BUGVERBOSE_DETAILED) \
    $(wildcard include/config/BUG) \
    $(wildcard include/config/GENERIC_BUG_RELATIVE_POINTERS) \
  /k/include/linux/instrumentation.h \
    $(wildcard include/config/NOINSTR_VALIDATION) \
  /k/include/linux/once_lite.h \
  /k/include/linux/panic.h \
    $(wildcard include/config/PANIC_TIMEOUT) \
  /k/include/linux/stdarg.h \
  /k/include/linux/printk.h \
    $(wildcard include/config/MESSAGE_LOGLEVEL_DEFAULT) \
    $(wildcard include/config/CONSOLE_LOGLEVEL_DEFAULT) \
    $(wildcard include/config/CONSOLE_LOGLEVEL_QUIET) \
    $(wildcard include/config/EARLY_PRINTK) \
    $(wildcard include/config/DYNAMIC_DEBUG) \
  /k/include/linux/kern_levels.h \
  /k/include/linux/ratelimit_types.h \
  /k/include/uapi/linux/param.h \
  /k/arch/arm64/include/uapi/asm/param.h \
  /k/include/asm-generic/param.h \
    $(wildcard include/config/HZ) \
  /k/include/uapi/asm-generic/param.h \
  /k/include/linux/spinlock_types_raw.h \
    $(wildcard include/config/DEBUG_SPINLOCK) \
    $(wildcard include/config/DEBUG_LOCK_ALLOC) \
  /k/arch/arm64/include/asm/spinlock_types.h \
  /k/include/asm-generic/qspinlock_types.h \
    $(wildcard include/config/NR_CPUS) \
  /k/include/asm-generic/qrwlock_types.h \
  /k/arch/arm64/include/uapi/asm/byteorder.h \
  /k/include/linux/byteorder/little_endian.h \
  /k/include/uapi/linux/byteorder/little_endian.h \
  /k/include/linux/swab.h \
  /k/include/uapi/linux/swab.h \
  /k/arch/arm64/include/generated/uapi/asm/swab.h \
  /k/include/uapi/asm-generic/swab.h \
  /k/include/linux/byteorder/generic.h \
  /k/include/linux/lockdep_types.h \
    $(wildcard include/config/PROVE_RAW_LOCK_NESTING) \
    $(wildcard include/config/LOCKDEP) \
    $(wildcard include/config/LOCK_STAT) \
  /k/include/linux/dynamic_debug.h \
  /k/include/linux/jump_label.h \
    $(wildcard include/config/HAVE_ARCH_JUMP_LABEL_RELATIVE) \
  /k/include/linux/cleanup.h \
  /k/include/linux/err.h \
  /k/arch/arm64/include/generated/uapi/asm/errno.h \
  /k/include/uapi/asm-generic/errno.h \
  /k/include/uapi/asm-generic/errno-base.h \
  /k/include/linux/args.h \
  /k/arch/arm64/include/asm/jump_label.h \
  /k/arch/arm64/include/asm/insn.h \
  /k/include/linux/kmsan-checks.h \
    $(wildcard include/config/KMSAN) \
  /k/include/asm-generic/bitops/instrumented-atomic.h \
  /k/include/asm-generic/bitops/lock.h \
  /k/include/asm-generic/bitops/instrumented-lock.h \
  /k/include/asm-generic/bitops/non-atomic.h \
  /k/include/asm-generic/bitops/non-instrumented-non-atomic.h \
  /k/include/asm-generic/bitops/le.h \
  /k/include/asm-generic/bitops/ext2-atomic-setbit.h \
  /k/include/linux/kasan-enabled.h \
    $(wildcard include/config/ARCH_DEFER_KASAN) \
    $(wildcard include/config/KASAN) \
  /k/include/linux/static_key.h \
  /k/arch/arm64/include/asm/cputype.h \
  /k/arch/arm64/include/asm/sysreg.h \
    $(wildcard include/config/BROKEN_GAS_INST) \
    $(wildcard include/config/ARM64_PA_BITS_52) \
    $(wildcard include/config/ARM64_4K_PAGES) \
    $(wildcard include/config/ARM64_16K_PAGES) \
    $(wildcard include/config/ARM64_64K_PAGES) \
    $(wildcard include/config/AMPERE_ERRATUM_AC04_CPU_23) \
  /k/include/linux/kasan-tags.h \
  /k/arch/arm64/include/asm/gpr-num.h \
  /k/arch/arm64/include/generated/asm/sysreg-defs.h \
  /k/include/linux/bitfield.h \
  /k/arch/arm64/include/asm/mte-def.h \
  /k/include/linux/math64.h \
    $(wildcard include/config/ARCH_SUPPORTS_INT128) \
  /k/include/linux/math.h \
  /k/arch/arm64/include/generated/asm/div64.h \
  /k/include/asm-generic/div64.h \
    $(wildcard include/config/CC_OPTIMIZE_FOR_PERFORMANCE) \
  /k/include/vdso/math64.h \
  /k/include/linux/time64.h \
  /k/include/vdso/time64.h \
  /k/include/uapi/linux/time.h \
  /k/include/uapi/linux/time_types.h \
  /k/include/linux/time32.h \
  /k/include/linux/timex.h \
  /k/include/uapi/linux/timex.h \
  /k/arch/arm64/include/asm/timex.h \
  /k/arch/arm64/include/asm/arch_timer.h \
    $(wildcard include/config/ARM_ARCH_TIMER_OOL_WORKAROUND) \
  /k/arch/arm64/include/asm/hwcap.h \
  /k/arch/arm64/include/uapi/asm/hwcap.h \
  /k/arch/arm64/include/asm/cpufeature.h \
    $(wildcard include/config/ARM64_SW_TTBR0_PAN) \
    $(wildcard include/config/ARM64_DEBUG_PRIORITY_MASKING) \
    $(wildcard include/config/ARM64_BTI_KERNEL) \
    $(wildcard include/config/ARM64_PA_BITS) \
    $(wildcard include/config/ARM64_HW_AFDBM) \
    $(wildcard include/config/ARM64_AMU_EXTN) \
    $(wildcard include/config/ARM64_LPA2) \
  /k/include/linux/kernel.h \
    $(wildcard include/config/PREEMPT_VOLUNTARY_BUILD) \
    $(wildcard include/config/PREEMPT_DYNAMIC) \
    $(wildcard include/config/HAVE_PREEMPT_DYNAMIC_CALL) \
    $(wildcard include/config/HAVE_PREEMPT_DYNAMIC_KEY) \
    $(wildcard include/config/PREEMPT_) \
    $(wildcard include/config/DEBUG_ATOMIC_SLEEP) \
    $(wildcard include/config/MMU) \
    $(wildcard include/config/PROVE_LOCKING) \
  /k/include/linux/align.h \
  /k/include/vdso/align.h \
  /k/include/linux/array_size.h \
  /k/include/linux/kstrtox.h \
  /k/include/linux/log2.h \
    $(wildcard include/config/ARCH_HAS_ILOG2_U32) \
    $(wildcard include/config/ARCH_HAS_ILOG2_U64) \
  /k/include/linux/minmax.h \
  /k/include/linux/sprintf.h \
  /k/include/linux/static_call_types.h \
    $(wildcard include/config/HAVE_STATIC_CALL) \
  /k/include/linux/trace_printk.h \
  /k/include/linux/instruction_pointer.h \
  /k/include/linux/util_macros.h \
    $(wildcard include/config/FOO_SUSPEND) \
  /k/include/linux/wordpart.h \
  /k/include/linux/cpumask.h \
    $(wildcard include/config/FORCE_NR_CPUS) \
    $(wildcard include/config/HOTPLUG_CPU) \
    $(wildcard include/config/DEBUG_PER_CPU_MAPS) \
    $(wildcard include/config/CPUMASK_OFFSTACK) \
  /k/include/linux/bitmap.h \
  /k/include/linux/errno.h \
  /k/include/uapi/linux/errno.h \
  /k/include/linux/find.h \
  /k/include/linux/string.h \
    $(wildcard include/config/BINARY_PRINTF) \
  /k/include/uapi/linux/string.h \
  /k/arch/arm64/include/asm/string.h \
    $(wildcard include/config/ARCH_HAS_UACCESS_FLUSHCACHE) \
  /k/include/linux/fortify-string.h \
    $(wildcard include/config/CC_HAS_KASAN_MEMINTRINSIC_PREFIX) \
    $(wildcard include/config/GENERIC_ENTRY) \
  /k/include/linux/bitmap-str.h \
  /k/include/linux/cpumask_types.h \
  /k/include/linux/threads.h \
    $(wildcard include/config/BASE_SMALL) \
  /k/include/linux/gfp_types.h \
  /k/include/linux/numa.h \
    $(wildcard include/config/NUMA_KEEP_MEMINFO) \
    $(wildcard include/config/NUMA) \
    $(wildcard include/config/HAVE_ARCH_NODE_DEV_GROUP) \
  /k/include/linux/nodemask.h \
    $(wildcard include/config/HIGHMEM) \
  /k/include/linux/nodemask_types.h \
    $(wildcard include/config/NODES_SHIFT) \
  /k/include/linux/random.h \
    $(wildcard include/config/VMGENID) \
  /k/include/uapi/linux/random.h \
  /k/include/uapi/linux/ioctl.h \
  /k/arch/arm64/include/generated/uapi/asm/ioctl.h \
  /k/include/asm-generic/ioctl.h \
  /k/include/uapi/asm-generic/ioctl.h \
  /k/include/linux/irqnr.h \
  /k/include/uapi/linux/irqnr.h \
  /k/arch/arm64/include/asm/sparsemem.h \
  /k/arch/arm64/include/asm/pgtable-prot.h \
    $(wildcard include/config/HAVE_ARCH_USERFAULTFD_WP) \
  /k/arch/arm64/include/asm/memory.h \
    $(wildcard include/config/ARM64_VA_BITS) \
    $(wildcard include/config/KASAN_SHADOW_OFFSET) \
    $(wildcard include/config/RANDOMIZE_BASE) \
    $(wildcard include/config/DEBUG_VIRTUAL) \
    $(wildcard include/config/EFI) \
    $(wildcard include/config/ARM_GIC_V3_ITS) \
  /k/include/linux/sizes.h \
  /k/arch/arm64/include/asm/page-def.h \
  /k/include/vdso/page.h \
    $(wildcard include/config/PAGE_SHIFT) \
  /k/include/linux/mmdebug.h \
    $(wildcard include/config/DEBUG_VM) \
    $(wildcard include/config/DEBUG_VM_IRQSOFF) \
    $(wildcard include/config/DEBUG_VM_PGFLAGS) \
  /k/arch/arm64/include/asm/boot.h \
  /k/arch/arm64/include/asm/sections.h \
  /k/include/asm-generic/sections.h \
    $(wildcard include/config/HAVE_FUNCTION_DESCRIPTORS) \
  /k/include/asm-generic/memory_model.h \
    $(wildcard include/config/FLATMEM) \
    $(wildcard include/config/SPARSEMEM_VMEMMAP) \
    $(wildcard include/config/SPARSEMEM) \
  /k/include/linux/pfn.h \
  /k/arch/arm64/include/asm/pgtable-hwdef.h \
    $(wildcard include/config/PGTABLE_LEVELS) \
    $(wildcard include/config/ARM64_CONT_PTE_SHIFT) \
    $(wildcard include/config/ARM64_CONT_PMD_SHIFT) \
    $(wildcard include/config/ARM64_VA_BITS_52) \
  /k/arch/arm64/include/asm/pgtable-types.h \
  /k/include/asm-generic/pgtable-nop4d.h \
  /k/arch/arm64/include/asm/rsi.h \
  /k/arch/arm64/include/asm/rsi_cmds.h \
  /k/include/linux/arm-smccc.h \
    $(wildcard include/config/HAVE_ARM_SMCCC) \
    $(wildcard include/config/ARM) \
  /k/include/linux/uuid.h \
  /k/arch/arm64/include/asm/rsi_smc.h \
  /k/arch/arm64/include/generated/asm/kernel-hwcap.h \
  /k/include/linux/percpu.h \
    $(wildcard include/config/KMALLOC_PARTITION_CACHES) \
    $(wildcard include/config/PAGE_SIZE_4KB) \
    $(wildcard include/config/NEED_PER_CPU_PAGE_FIRST_CHUNK) \
    $(wildcard include/config/HAVE_SETUP_PER_CPU_AREA) \
  /k/include/linux/alloc_tag.h \
    $(wildcard include/config/MEM_ALLOC_PROFILING_DEBUG) \
    $(wildcard include/config/MEM_ALLOC_PROFILING) \
    $(wildcard include/config/ARCH_MODULE_NEEDS_WEAK_PER_CPU) \
    $(wildcard include/config/MEM_ALLOC_PROFILING_ENABLED_BY_DEFAULT) \
  /k/include/linux/codetag.h \
    $(wildcard include/config/CODE_TAGGING) \
  /k/include/linux/preempt.h \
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
  /k/arch/arm64/include/asm/preempt.h \
  /k/include/linux/thread_info.h \
    $(wildcard include/config/THREAD_INFO_IN_TASK) \
    $(wildcard include/config/ARCH_HAS_PREEMPT_LAZY) \
    $(wildcard include/config/HAVE_ARCH_WITHIN_STACK_FRAMES) \
    $(wildcard include/config/SH) \
  /k/include/linux/restart_block.h \
  /k/arch/arm64/include/asm/current.h \
  /k/arch/arm64/include/asm/thread_info.h \
    $(wildcard include/config/ARM64_MPAM) \
  /k/arch/arm64/include/asm/stack_pointer.h \
  /k/arch/arm64/include/asm/percpu.h \
  /k/include/asm-generic/percpu.h \
  /k/include/linux/percpu-defs.h \
    $(wildcard include/config/DEBUG_FORCE_WEAK_PER_CPU) \
    $(wildcard include/config/AMD_MEM_ENCRYPT) \
  /k/include/linux/smp.h \
    $(wildcard include/config/UP_LATE_INIT) \
    $(wildcard include/config/CSD_LOCK_WAIT_DEBUG) \
  /k/include/linux/smp_types.h \
  /k/include/linux/llist.h \
    $(wildcard include/config/ARCH_HAVE_NMI_SAFE_CMPXCHG) \
  /k/arch/arm64/include/asm/smp.h \
    $(wildcard include/config/ARM64_ACPI_PARKING_PROTOCOL) \
  /k/include/linux/irqflags.h \
    $(wildcard include/config/TRACE_IRQFLAGS) \
    $(wildcard include/config/IRQSOFF_TRACER) \
    $(wildcard include/config/PREEMPT_TRACER) \
    $(wildcard include/config/DEBUG_IRQFLAGS) \
    $(wildcard include/config/TRACE_IRQFLAGS_SUPPORT) \
  /k/include/linux/irqflags_types.h \
  /k/arch/arm64/include/asm/irqflags.h \
  /k/arch/arm64/include/asm/ptrace.h \
  /k/arch/arm64/include/uapi/asm/ptrace.h \
  /k/arch/arm64/include/uapi/asm/sve_context.h \
  /k/include/linux/irqchip/arm-gic-v3-prio.h \
  /k/arch/arm64/include/asm/stacktrace/frame.h \
  /k/include/linux/sched.h \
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
  /k/include/uapi/linux/sched.h \
  /k/arch/arm64/include/asm/processor.h \
    $(wildcard include/config/KUSER_HELPERS) \
    $(wildcard include/config/ARM64_FORCE_52BIT) \
    $(wildcard include/config/HAVE_HW_BREAKPOINT) \
    $(wildcard include/config/ARM64_TAGGED_ADDR_ABI) \
  /k/include/vdso/processor.h \
  /k/arch/arm64/include/asm/vdso/processor.h \
  /k/arch/arm64/include/asm/hw_breakpoint.h \
    $(wildcard include/config/CPU_PM) \
  /k/arch/arm64/include/asm/virt.h \
    $(wildcard include/config/KVM) \
  /k/arch/arm64/include/asm/kasan.h \
  /k/arch/arm64/include/asm/mte-kasan.h \
  /k/arch/arm64/include/asm/pointer_auth.h \
  /k/include/uapi/linux/prctl.h \
  /k/arch/arm64/include/asm/spectre.h \
  /k/arch/arm64/include/asm/fpsimd.h \
  /k/arch/arm64/include/uapi/asm/sigcontext.h \
  /k/include/linux/futex_types.h \
    $(wildcard include/config/FUTEX) \
    $(wildcard include/config/FUTEX_PRIVATE_HASH) \
    $(wildcard include/config/FUTEX_ROBUST_UNLOCK) \
  /k/include/linux/mutex_types.h \
    $(wildcard include/config/MUTEX_SPIN_ON_OWNER) \
    $(wildcard include/config/DEBUG_MUTEXES) \
  /k/include/linux/osq_lock.h \
  /k/include/linux/spinlock_types.h \
  /k/include/linux/rwlock_types.h \
  /k/include/linux/pid_types.h \
  /k/include/linux/sem_types.h \
  /k/include/linux/shm.h \
  /k/arch/arm64/include/asm/page.h \
  /k/include/linux/personality.h \
  /k/include/uapi/linux/personality.h \
  /k/include/asm-generic/getorder.h \
  /k/arch/arm64/include/asm/shmparam.h \
  /k/include/asm-generic/shmparam.h \
  /k/include/linux/kmsan_types.h \
  /k/include/linux/plist_types.h \
  /k/include/linux/hrtimer_types.h \
  /k/include/linux/timerqueue_types.h \
  /k/include/linux/rbtree_types.h \
  /k/include/linux/timer_types.h \
  /k/include/linux/seccomp_types.h \
    $(wildcard include/config/SECCOMP) \
  /k/include/linux/refcount_types.h \
  /k/include/linux/resource.h \
  /k/include/uapi/linux/resource.h \
  /k/arch/arm64/include/generated/uapi/asm/resource.h \
  /k/include/asm-generic/resource.h \
  /k/include/uapi/asm-generic/resource.h \
  /k/include/linux/latencytop.h \
  /k/include/linux/sched/prio.h \
  /k/include/linux/sched/types.h \
  /k/include/linux/signal_types.h \
    $(wildcard include/config/OLD_SIGACTION) \
  /k/include/uapi/linux/signal.h \
  /k/arch/arm64/include/asm/signal.h \
  /k/arch/arm64/include/uapi/asm/signal.h \
  /k/include/asm-generic/signal.h \
  /k/include/uapi/asm-generic/signal.h \
  /k/include/uapi/asm-generic/signal-defs.h \
  /k/arch/arm64/include/generated/uapi/asm/siginfo.h \
  /k/include/uapi/asm-generic/siginfo.h \
  /k/include/linux/spinlock.h \
  /k/include/linux/bottom_half.h \
  /k/include/linux/lockdep.h \
    $(wildcard include/config/DEBUG_LOCKING_API_SELFTESTS) \
  /k/arch/arm64/include/generated/asm/mmiowb.h \
  /k/include/asm-generic/mmiowb.h \
    $(wildcard include/config/MMIOWB) \
  /k/arch/arm64/include/asm/spinlock.h \
  /k/arch/arm64/include/generated/asm/qspinlock.h \
  /k/include/asm-generic/qspinlock.h \
  /k/arch/arm64/include/generated/asm/qrwlock.h \
  /k/include/asm-generic/qrwlock.h \
  /k/include/linux/rwlock.h \
  /k/include/linux/spinlock_api_smp.h \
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
  /k/include/linux/rwlock_api_smp.h \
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
  /k/include/linux/syscall_user_dispatch_types.h \
  /k/include/linux/mm_types_task.h \
    $(wildcard include/config/ARCH_WANT_BATCHED_UNMAP_TLB_FLUSH) \
  /k/arch/arm64/include/asm/tlbbatch.h \
  /k/include/linux/netdevice_xmit.h \
    $(wildcard include/config/NET_ACT_MIRRED) \
    $(wildcard include/config/NET_EGRESS) \
    $(wildcard include/config/NF_DUP_NETDEV) \
  /k/include/linux/task_io_accounting.h \
    $(wildcard include/config/TASK_IO_ACCOUNTING) \
  /k/include/linux/posix-timers_types.h \
  /k/include/linux/rseq_types.h \
    $(wildcard include/config/RSEQ) \
    $(wildcard include/config/RSEQ_SLICE_EXTENSION) \
  /k/include/linux/irq_work_types.h \
  /k/include/linux/workqueue_types.h \
  /k/include/linux/seqlock_types.h \
  /k/include/linux/kcsan.h \
  /k/include/linux/rv.h \
    $(wildcard include/config/RV_LTL_MONITOR) \
    $(wildcard include/config/RV_HA_MONITOR) \
    $(wildcard include/config/RV_REACTORS) \
  /k/include/linux/uidgid_types.h \
  /k/include/linux/tracepoint-defs.h \
  /k/include/linux/unwind_deferred_types.h \
  /k/arch/arm64/include/generated/asm/kmap_size.h \
  /k/include/asm-generic/kmap_size.h \
    $(wildcard include/config/DEBUG_KMAP_LOCAL) \
  /k/include/generated/rq-offsets.h \
  /k/include/linux/sched/ext.h \
    $(wildcard include/config/EXT_GROUP_SCHED) \
  /k/include/clocksource/arm_arch_timer.h \
    $(wildcard include/config/ARM_ARCH_TIMER) \
  /k/include/linux/timecounter.h \
  /k/include/asm-generic/timex.h \
  /k/include/vdso/time32.h \
  /k/include/vdso/time.h \
  /k/arch/arm64/include/asm/compat.h \
  /k/include/asm-generic/compat.h \
    $(wildcard include/config/COMPAT_FOR_U64_ALIGNMENT) \
  /k/include/linux/sched/task_stack.h \
    $(wildcard include/config/STACK_GROWSUP) \
    $(wildcard include/config/DEBUG_STACK_USAGE) \
  /k/include/uapi/linux/magic.h \
  /k/include/linux/refcount.h \
  /k/include/linux/kasan.h \
    $(wildcard include/config/KASAN_STACK) \
    $(wildcard include/config/KASAN_VMALLOC) \
  /k/include/uapi/linux/stat.h \
  /k/include/linux/uidgid.h \
    $(wildcard include/config/MULTIUSER) \
    $(wildcard include/config/USER_NS) \
  /k/include/linux/highuid.h \
  /k/include/linux/buildid.h \
    $(wildcard include/config/VMCORE_INFO) \
  /k/include/linux/kmod.h \
  /k/include/linux/umh.h \
  /k/include/linux/gfp.h \
    $(wildcard include/config/ZONE_DMA) \
    $(wildcard include/config/ZONE_DMA32) \
    $(wildcard include/config/ZONE_DEVICE) \
    $(wildcard include/config/CONTIG_ALLOC) \
  /k/include/linux/mmzone.h \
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
  /k/include/linux/list_nulls.h \
  /k/include/linux/wait.h \
  /k/include/linux/seqlock.h \
    $(wildcard include/config/CC_IS_GCC) \
    $(wildcard include/config/GCC_VERSION) \
    $(wildcard include/config/UBSAN_ALIGNMENT) \
  /k/include/linux/mutex.h \
  /k/include/linux/debug_locks.h \
  /k/include/linux/pageblock-flags.h \
    $(wildcard include/config/HUGETLB_PAGE_SIZE_VARIABLE) \
  /k/include/linux/page-flags-layout.h \
  /k/include/generated/bounds.h \
  /k/include/linux/mm_types.h \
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
  /k/include/linux/auxvec.h \
  /k/include/uapi/linux/auxvec.h \
  /k/arch/arm64/include/uapi/asm/auxvec.h \
  /k/include/linux/kref.h \
  /k/include/linux/rbtree.h \
  /k/include/linux/rcupdate.h \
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
  /k/include/linux/context_tracking_irq.h \
    $(wildcard include/config/CONTEXT_TRACKING_IDLE) \
  /k/include/linux/rcutree.h \
  /k/include/linux/maple_tree.h \
    $(wildcard include/config/MAPLE_RCU_DISABLED) \
    $(wildcard include/config/DEBUG_MAPLE_TREE) \
  /k/include/linux/rwsem.h \
    $(wildcard include/config/RWSEM_SPIN_ON_OWNER) \
    $(wildcard include/config/DEBUG_RWSEMS) \
  /k/include/linux/completion.h \
  /k/include/linux/swait.h \
  /k/include/linux/uprobes.h \
  /k/include/linux/timer.h \
    $(wildcard include/config/DEBUG_OBJECTS_TIMERS) \
    $(wildcard include/config/NO_HZ_COMMON) \
  /k/include/linux/ktime.h \
  /k/include/linux/jiffies.h \
  /k/include/vdso/jiffies.h \
  /k/include/generated/timeconst.h \
  /k/include/vdso/ktime.h \
  /k/include/linux/timekeeping.h \
    $(wildcard include/config/POSIX_AUX_CLOCKS) \
    $(wildcard include/config/GENERIC_CMOS_UPDATE) \
  /k/include/linux/clocksource_ids.h \
  /k/include/linux/debugobjects.h \
    $(wildcard include/config/DEBUG_OBJECTS) \
    $(wildcard include/config/DEBUG_OBJECTS_FREE) \
  /k/arch/arm64/include/asm/uprobes.h \
  /k/arch/arm64/include/asm/debug-monitors.h \
  /k/arch/arm64/include/asm/esr.h \
  /k/arch/arm64/include/asm/probes.h \
  /k/include/linux/workqueue.h \
    $(wildcard include/config/DEBUG_OBJECTS_WORK) \
    $(wildcard include/config/FREEZER) \
    $(wildcard include/config/WQ_WATCHDOG) \
  /k/include/linux/percpu_counter.h \
  /k/arch/arm64/include/asm/mmu.h \
    $(wildcard include/config/ARM64_E0PD) \
  /k/include/linux/page-flags.h \
    $(wildcard include/config/PAGE_IDLE_FLAG) \
    $(wildcard include/config/ARCH_USES_PG_ARCH_2) \
    $(wildcard include/config/ARCH_USES_PG_ARCH_3) \
    $(wildcard include/config/MIGRATION) \
    $(wildcard include/config/DEBUG_KMAP_LOCAL_FORCE_MAP) \
  /k/include/linux/local_lock.h \
  /k/include/linux/local_lock_internal.h \
  /k/include/linux/zswap.h \
    $(wildcard include/config/ZSWAP) \
  /k/include/linux/memory_hotplug.h \
    $(wildcard include/config/ARCH_HAS_ADD_PAGES) \
    $(wildcard include/config/MEMORY_HOTREMOVE) \
  /k/include/linux/notifier.h \
  /k/include/linux/srcu.h \
    $(wildcard include/config/TINY_SRCU) \
    $(wildcard include/config/NEED_SRCU_NMI_SAFE) \
  /k/include/linux/rcu_segcblist.h \
  /k/include/linux/srcutree.h \
  /k/include/linux/rcu_node_tree.h \
    $(wildcard include/config/RCU_FANOUT) \
    $(wildcard include/config/RCU_FANOUT_LEAF) \
  /k/arch/arm64/include/generated/asm/mmzone.h \
  /k/include/asm-generic/mmzone.h \
  /k/include/linux/topology.h \
    $(wildcard include/config/USE_PERCPU_NUMA_NODE_ID) \
    $(wildcard include/config/SCHED_SMT) \
    $(wildcard include/config/GENERIC_ARCH_TOPOLOGY) \
  /k/include/linux/arch_topology.h \
  /k/arch/arm64/include/asm/topology.h \
  /k/arch/arm64/include/asm/numa.h \
  /k/include/asm-generic/numa.h \
    $(wildcard include/config/NUMA_EMU) \
  /k/include/asm-generic/topology.h \
  /k/include/linux/sysctl.h \
    $(wildcard include/config/SYSCTL) \
  /k/include/uapi/linux/sysctl.h \
  /k/include/linux/elf.h \
    $(wildcard include/config/ARCH_HAVE_EXTRA_ELF_NOTES) \
    $(wildcard include/config/ARCH_USE_GNU_PROPERTY) \
    $(wildcard include/config/ARCH_HAVE_ELF_PROT) \
  /k/arch/arm64/include/asm/elf.h \
    $(wildcard include/config/COMPAT_VDSO) \
  /k/arch/arm64/include/generated/asm/user.h \
  /k/include/asm-generic/user.h \
  /k/include/uapi/linux/elf.h \
  /k/include/uapi/linux/elf-em.h \
  /k/include/linux/fs.h \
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
  /k/include/linux/fs/super.h \
  /k/include/linux/fs/super_types.h \
    $(wildcard include/config/QUOTA) \
    $(wildcard include/config/FS_ENCRYPTION) \
    $(wildcard include/config/FS_VERITY) \
  /k/include/linux/fs_dirent.h \
  /k/include/linux/errseq.h \
  /k/include/linux/list_lru.h \
  /k/include/linux/shrinker.h \
    $(wildcard include/config/SHRINKER_DEBUG) \
  /k/include/linux/xarray.h \
    $(wildcard include/config/XARRAY_MULTI) \
  /k/include/linux/sched/mm.h \
    $(wildcard include/config/MMU_LAZY_TLB_REFCOUNT) \
    $(wildcard include/config/ARCH_HAS_MEMBARRIER_CALLBACKS) \
    $(wildcard include/config/ARCH_HAS_SYNC_CORE_BEFORE_USERMODE) \
  /k/include/linux/sync_core.h \
    $(wildcard include/config/ARCH_HAS_PREPARE_SYNC_CORE_CMD) \
  /k/include/linux/sched/coredump.h \
  /k/include/linux/list_bl.h \
  /k/include/linux/bit_spinlock.h \
  /k/include/linux/percpu-rwsem.h \
  /k/include/linux/rcuwait.h \
  /k/include/linux/sched/signal.h \
    $(wildcard include/config/SCHED_AUTOGROUP) \
    $(wildcard include/config/BSD_PROCESS_ACCT) \
    $(wildcard include/config/TASKSTATS) \
  /k/include/linux/rculist.h \
    $(wildcard include/config/PROVE_RCU_LIST) \
  /k/include/linux/signal.h \
    $(wildcard include/config/DYNAMIC_SIGFRAME) \
    $(wildcard include/config/PROC_FS) \
  /k/include/linux/sched/jobctl.h \
  /k/include/linux/sched/task.h \
    $(wildcard include/config/HAVE_EXIT_THREAD) \
    $(wildcard include/config/ARCH_WANTS_DYNAMIC_TASK_STRUCT) \
    $(wildcard include/config/HAVE_ARCH_THREAD_STRUCT_WHITELIST) \
  /k/include/linux/uaccess.h \
    $(wildcard include/config/ARCH_HAS_SUBPAGE_FAULTS) \
    $(wildcard include/config/ARCH_MEMORY_ORDER_TSO) \
    $(wildcard include/config/HARDENED_USERCOPY) \
  /k/include/linux/fault-inject-usercopy.h \
    $(wildcard include/config/FAULT_INJECTION_USERCOPY) \
  /k/include/linux/nospec.h \
  /k/include/linux/ucopysize.h \
    $(wildcard include/config/HARDENED_USERCOPY_DEFAULT_ON) \
  /k/arch/arm64/include/asm/uaccess.h \
    $(wildcard include/config/CC_HAS_ASM_GOTO_OUTPUT) \
  /k/arch/arm64/include/asm/kernel-pgtable.h \
    $(wildcard include/config/RELOCATABLE) \
  /k/arch/arm64/include/asm/asm-extable.h \
  /k/arch/arm64/include/asm/mte.h \
  /k/arch/arm64/include/asm/extable.h \
    $(wildcard include/config/BPF_JIT) \
  /k/include/asm-generic/access_ok.h \
    $(wildcard include/config/ALTERNATE_USER_ADDRESS_SPACE) \
  /k/include/linux/cred.h \
  /k/include/linux/capability.h \
  /k/include/uapi/linux/capability.h \
  /k/include/linux/key.h \
    $(wildcard include/config/KEY_NOTIFICATIONS) \
    $(wildcard include/config/NET) \
  /k/include/linux/assoc_array.h \
    $(wildcard include/config/ASSOCIATIVE_ARRAY) \
  /k/include/linux/sched/user.h \
    $(wildcard include/config/VFIO_PCI_ZDEV_KVM) \
    $(wildcard include/config/IOMMUFD) \
    $(wildcard include/config/SECRETMEM) \
    $(wildcard include/config/WATCH_QUEUE) \
  /k/include/linux/ratelimit.h \
  /k/include/linux/pid.h \
  /k/include/linux/rhashtable-types.h \
  /k/include/linux/posix-timers.h \
  /k/include/linux/alarmtimer.h \
    $(wildcard include/config/RTC_CLASS) \
  /k/include/linux/hrtimer.h \
    $(wildcard include/config/HIGH_RES_TIMERS) \
    $(wildcard include/config/TIME_LOW_RES) \
    $(wildcard include/config/TIMERFD) \
  /k/include/linux/hrtimer_defs.h \
  /k/include/linux/timerqueue.h \
  /k/include/linux/hrtimer_rearm.h \
    $(wildcard include/config/HRTIMER_REARM_DEFERRED) \
  /k/include/linux/rcuref.h \
  /k/include/linux/rcu_sync.h \
  /k/include/linux/quota.h \
    $(wildcard include/config/QUOTA_NETLINK_INTERFACE) \
  /k/include/uapi/linux/dqblk_xfs.h \
  /k/include/linux/dqblk_v1.h \
  /k/include/linux/dqblk_v2.h \
  /k/include/linux/dqblk_qtree.h \
  /k/include/linux/projid.h \
  /k/include/uapi/linux/quota.h \
  /k/include/linux/unicode.h \
  /k/include/linux/dcache.h \
  /k/include/linux/rculist_bl.h \
  /k/include/linux/lockref.h \
    $(wildcard include/config/ARCH_USE_CMPXCHG_LOCKREF) \
  /k/include/linux/stringhash.h \
    $(wildcard include/config/DCACHE_WORD_ACCESS) \
  /k/include/linux/hash.h \
    $(wildcard include/config/HAVE_ARCH_HASH) \
  /k/include/linux/vfsdebug.h \
    $(wildcard include/config/DEBUG_VFS) \
  /k/include/linux/wait_bit.h \
  /k/include/linux/kdev_t.h \
  /k/include/uapi/linux/kdev_t.h \
  /k/include/linux/path.h \
  /k/include/linux/radix-tree.h \
  /k/include/linux/semaphore.h \
  /k/include/linux/fcntl.h \
    $(wildcard include/config/ARCH_32BIT_OFF_T) \
  /k/include/uapi/linux/fcntl.h \
  /k/arch/arm64/include/uapi/asm/fcntl.h \
  /k/include/uapi/asm-generic/fcntl.h \
  /k/include/uapi/linux/openat2.h \
  /k/include/linux/migrate_mode.h \
  /k/include/linux/delayed_call.h \
  /k/include/linux/ioprio.h \
  /k/include/linux/sched/rt.h \
  /k/include/linux/iocontext.h \
    $(wildcard include/config/BLK_ICQ) \
  /k/include/uapi/linux/ioprio.h \
  /k/include/linux/mount.h \
  /k/include/linux/mnt_idmapping.h \
  /k/include/linux/slab.h \
    $(wildcard include/config/FAILSLAB) \
    $(wildcard include/config/KFENCE) \
    $(wildcard include/config/SLUB_TINY) \
    $(wildcard include/config/SLUB_DEBUG) \
    $(wildcard include/config/KMALLOC_PARTITION_RANDOM) \
    $(wildcard include/config/KMALLOC_PARTITION_TYPED) \
    $(wildcard include/config/SLAB_BUCKETS) \
    $(wildcard include/config/KVFREE_RCU_BATCHED) \
  /k/include/linux/percpu-refcount.h \
  /k/include/linux/rw_hint.h \
  /k/include/linux/file_ref.h \
  /k/include/uapi/linux/fs.h \
  /k/include/linux/kobject.h \
    $(wildcard include/config/UEVENT_HELPER) \
    $(wildcard include/config/DEBUG_KOBJECT_RELEASE) \
  /k/include/linux/sysfs.h \
  /k/include/linux/kernfs.h \
    $(wildcard include/config/KERNFS) \
  /k/include/linux/idr.h \
  /k/include/linux/kobject_ns.h \
  /k/include/linux/moduleparam.h \
    $(wildcard include/config/ALPHA) \
    $(wildcard include/config/PPC64) \
  /k/include/linux/rbtree_latch.h \
  /k/include/linux/error-injection.h \
  /k/include/asm-generic/error-injection.h \
  /k/arch/arm64/include/asm/module.h \
  /k/include/asm-generic/module.h \
    $(wildcard include/config/HAVE_MOD_ARCH_SPECIFIC) \
  /k/include/linux/platform_device.h \
    $(wildcard include/config/HAS_IOMEM) \
    $(wildcard include/config/SUSPEND) \
    $(wildcard include/config/HIBERNATE_CALLBACKS) \
    $(wildcard include/config/PM_SLEEP) \
    $(wildcard include/config/SUPERH) \
  /k/include/linux/device.h \
    $(wildcard include/config/GENERIC_MSI_IRQ) \
    $(wildcard include/config/ENERGY_MODEL) \
    $(wildcard include/config/PINCTRL) \
    $(wildcard include/config/ARCH_HAS_DMA_OPS) \
    $(wildcard include/config/DMA_DECLARE_COHERENT) \
    $(wildcard include/config/DMA_CMA) \
    $(wildcard include/config/SWIOTLB) \
    $(wildcard include/config/SWIOTLB_DYNAMIC) \
    $(wildcard include/config/PM) \
    $(wildcard include/config/OF) \
    $(wildcard include/config/DEVTMPFS) \
  /k/include/linux/dev_printk.h \
  /k/include/linux/energy_model.h \
  /k/include/linux/sched/cpufreq.h \
    $(wildcard include/config/CPU_FREQ) \
  /k/include/linux/sched/topology.h \
    $(wildcard include/config/SCHED_CLUSTER) \
    $(wildcard include/config/SCHED_MC) \
    $(wildcard include/config/CPU_FREQ_GOV_SCHEDUTIL) \
  /k/include/linux/sched/idle.h \
  /k/include/linux/sched/sd_flags.h \
  /k/include/linux/ioport.h \
  /k/include/linux/klist.h \
  /k/include/linux/pm.h \
    $(wildcard include/config/VT_CONSOLE_SLEEP) \
    $(wildcard include/config/CXL_SUSPEND) \
    $(wildcard include/config/PM_CLK) \
    $(wildcard include/config/PM_GENERIC_DOMAINS) \
  /k/include/linux/device/bus.h \
    $(wildcard include/config/ACPI) \
  /k/include/linux/device/class.h \
  /k/include/linux/device/devres.h \
  /k/include/linux/device/driver.h \
  /k/include/linux/device-id/acpi.h \
  /k/include/linux/device-id/of.h \
  /k/arch/arm64/include/generated/asm/device.h \
  /k/include/asm-generic/device.h \
  /k/include/linux/pm_wakeup.h \
  /k/include/linux/device-id/platform.h \
  /k/include/generated/uapi/linux/version.h \
  /k/include/media/v4l2-ctrls.h \
  /k/include/linux/videodev2.h \
  /k/include/uapi/linux/videodev2.h \
    $(wildcard include/config/VIDEO_ADV_DEBUG) \
  /k/include/uapi/linux/v4l2-common.h \
  /k/include/uapi/linux/v4l2-controls.h \
  /k/include/media/media-request.h \
    $(wildcard include/config/MEDIA_CONTROLLER) \
  /k/include/media/media-device.h \
  /k/include/linux/pci.h \
    $(wildcard include/config/PCI_IOV) \
    $(wildcard include/config/PCIEAER) \
    $(wildcard include/config/PCIEPORTBUS) \
    $(wildcard include/config/PCIEASPM) \
    $(wildcard include/config/HOTPLUG_PCI_PCIE) \
    $(wildcard include/config/PCIE_PTM) \
    $(wildcard include/config/PCI_MSI) \
    $(wildcard include/config/PCIE_DPC) \
    $(wildcard include/config/PCI_ATS) \
    $(wildcard include/config/PCI_PRI) \
    $(wildcard include/config/PCI_PASID) \
    $(wildcard include/config/PCI_P2PDMA) \
    $(wildcard include/config/PCI_DOE) \
    $(wildcard include/config/PCI_NPEM) \
    $(wildcard include/config/PCI_IDE) \
    $(wildcard include/config/PCI_TSM) \
    $(wildcard include/config/PCIE_TPH) \
    $(wildcard include/config/PCI_DOMAINS_GENERIC) \
    $(wildcard include/config/PCI) \
    $(wildcard include/config/CARDBUS) \
    $(wildcard include/config/HOTPLUG_PCI) \
    $(wildcard include/config/DEBUG_FS) \
    $(wildcard include/config/PCI_DOMAINS) \
    $(wildcard include/config/PCI_QUIRKS) \
    $(wildcard include/config/PCI_MMCONFIG) \
    $(wildcard include/config/ACPI_MCFG) \
    $(wildcard include/config/X86) \
    $(wildcard include/config/EEH) \
    $(wildcard include/config/S390) \
  /k/include/linux/device-id/pci.h \
  /k/include/linux/interrupt.h \
    $(wildcard include/config/IRQ_FORCED_THREADING) \
    $(wildcard include/config/GENERIC_IRQ_PROBE) \
  /k/include/linux/irqreturn.h \
  /k/include/linux/hardirq.h \
  /k/include/linux/context_tracking_state.h \
    $(wildcard include/config/CONTEXT_TRACKING_USER) \
    $(wildcard include/config/CONTEXT_TRACKING) \
    $(wildcard include/config/RCU_DYNTICKS_TORTURE) \
  /k/include/linux/ftrace_irq.h \
    $(wildcard include/config/HWLAT_TRACER) \
    $(wildcard include/config/OSNOISE_TRACER) \
  /k/include/linux/vtime.h \
    $(wildcard include/config/VIRT_CPU_ACCOUNTING) \
    $(wildcard include/config/HAVE_VIRT_CPU_ACCOUNTING_IDLE) \
    $(wildcard include/config/IRQ_TIME_ACCOUNTING) \
  /k/arch/arm64/include/asm/hardirq.h \
  /k/arch/arm64/include/asm/irq.h \
  /k/include/asm-generic/irq.h \
  /k/arch/arm64/include/asm/kvm_arm.h \
  /k/include/asm-generic/hardirq.h \
  /k/include/linux/irq.h \
    $(wildcard include/config/GENERIC_IRQ_EFFECTIVE_AFF_MASK) \
    $(wildcard include/config/GENERIC_IRQ_IPI) \
    $(wildcard include/config/IRQ_DOMAIN_HIERARCHY) \
    $(wildcard include/config/DEPRECATED_IRQ_CPU_ONOFFLINE) \
    $(wildcard include/config/GENERIC_IRQ_MIGRATION) \
    $(wildcard include/config/GENERIC_PENDING_IRQ) \
    $(wildcard include/config/HARDIRQS_SW_RESEND) \
    $(wildcard include/config/GENERIC_IRQ_CHIP) \
    $(wildcard include/config/GENERIC_IRQ_MULTI_HANDLER) \
  /k/include/linux/irqhandler.h \
  /k/include/linux/io.h \
    $(wildcard include/config/HAS_IOPORT_MAP) \
    $(wildcard include/config/STRICT_DEVMEM) \
  /k/arch/arm64/include/asm/io.h \
  /k/include/linux/pgtable.h \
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
  /k/arch/arm64/include/asm/pgtable.h \
    $(wildcard include/config/ARCH_SUPPORTS_PMD_PFNMAP) \
    $(wildcard include/config/PAGE_TABLE_CHECK) \
    $(wildcard include/config/ARM64_CONTPTE) \
  /k/arch/arm64/include/asm/proc-fns.h \
  /k/arch/arm64/include/asm/tlbflush.h \
  /k/include/linux/mmu_notifier.h \
  /k/include/linux/mmap_lock.h \
  /k/include/linux/interval_tree.h \
  /k/arch/arm64/include/asm/fixmap.h \
    $(wildcard include/config/ACPI_APEI_GHES) \
    $(wildcard include/config/ARM_SDE_INTERFACE) \
  /k/include/asm-generic/fixmap.h \
  /k/arch/arm64/include/asm/por.h \
  /k/include/linux/page_table_check.h \
  /k/include/asm-generic/pgtable_uffd.h \
    $(wildcard include/config/PTE_MARKER_UFFD_WP) \
  /k/arch/arm64/include/generated/asm/early_ioremap.h \
  /k/include/asm-generic/early_ioremap.h \
    $(wildcard include/config/GENERIC_EARLY_IOREMAP) \
  /k/include/asm-generic/io.h \
    $(wildcard include/config/GENERIC_IOMAP) \
    $(wildcard include/config/TRACE_MMIO_ACCESS) \
    $(wildcard include/config/HAS_IOPORT) \
    $(wildcard include/config/GENERIC_IOREMAP) \
  /k/include/asm-generic/pci_iomap.h \
    $(wildcard include/config/NO_GENERIC_PCI_IOPORT_MAP) \
    $(wildcard include/config/GENERIC_PCI_IOMAP) \
  /k/include/linux/logic_pio.h \
    $(wildcard include/config/INDIRECT_PIO) \
  /k/include/linux/fwnode.h \
  /k/arch/arm64/include/generated/asm/irq_regs.h \
  /k/include/asm-generic/irq_regs.h \
  /k/include/linux/irqdesc.h \
    $(wildcard include/config/GENERIC_IRQ_STAT_SNAPSHOT) \
    $(wildcard include/config/GENERIC_IRQ_DEBUGFS) \
    $(wildcard include/config/SPARSE_IRQ) \
    $(wildcard include/config/IRQ_DOMAIN) \
  /k/include/linux/irq_work.h \
    $(wildcard include/config/IRQ_WORK) \
  /k/arch/arm64/include/asm/irq_work.h \
  /k/arch/arm64/include/generated/asm/hw_irq.h \
  /k/include/asm-generic/hw_irq.h \
  /k/include/linux/resource_ext.h \
  /k/include/linux/msi_api.h \
  /k/include/uapi/linux/pci.h \
  /k/include/uapi/linux/pci_regs.h \
  /k/include/linux/pci_ids.h \
  /k/include/linux/dmapool.h \
    $(wildcard include/config/HAS_DMA) \
  /k/include/linux/scatterlist.h \
    $(wildcard include/config/NEED_SG_DMA_LENGTH) \
    $(wildcard include/config/NEED_SG_DMA_FLAGS) \
    $(wildcard include/config/DEBUG_SG) \
    $(wildcard include/config/SGL_ALLOC) \
    $(wildcard include/config/ARCH_NO_SG_CHAIN) \
    $(wildcard include/config/SG_POOL) \
  /k/include/linux/mm.h \
    $(wildcard include/config/HAVE_ARCH_MMAP_RND_BITS) \
    $(wildcard include/config/HAVE_ARCH_MMAP_RND_COMPAT_BITS) \
    $(wildcard include/config/PPC32) \
    $(wildcard include/config/X86_USER_SHADOW_STACK) \
    $(wildcard include/config/RISCV_USER_CFI) \
    $(wildcard include/config/ARCH_HAS_PKEYS) \
    $(wildcard include/config/ARCH_PKEY_BITS) \
    $(wildcard include/config/PARISC) \
    $(wildcard include/config/SPARC64) \
    $(wildcard include/config/HAVE_ARCH_USERFAULTFD_MINOR) \
    $(wildcard include/config/MSEAL_SYSTEM_MAPPINGS) \
    $(wildcard include/config/FIND_NORMAL_PAGE) \
    $(wildcard include/config/SHMEM) \
    $(wildcard include/config/ARCH_HAS_PTE_SPECIAL) \
    $(wildcard include/config/ARCH_SUPPORTS_PUD_PFNMAP) \
    $(wildcard include/config/ASYNC_KERNEL_PGTABLE_FREE) \
    $(wildcard include/config/SPLIT_PTE_PTLOCKS) \
    $(wildcard include/config/DEBUG_VM_RB) \
    $(wildcard include/config/PAGE_POISONING) \
    $(wildcard include/config/INIT_ON_ALLOC_DEFAULT_ON) \
    $(wildcard include/config/INIT_ON_FREE_DEFAULT_ON) \
    $(wildcard include/config/DEBUG_PAGEALLOC) \
    $(wildcard include/config/ARCH_WANT_OPTIMIZE_DAX_VMEMMAP) \
    $(wildcard include/config/HUGETLBFS) \
    $(wildcard include/config/MAPPING_DIRTY_HELPERS) \
    $(wildcard include/config/PAGE_POOL) \
  /k/include/linux/pgalloc_tag.h \
  /k/include/linux/range.h \
  /k/include/linux/page_ext.h \
  /k/include/linux/stacktrace.h \
    $(wildcard include/config/ARCH_STACKWALK) \
    $(wildcard include/config/STACKTRACE) \
    $(wildcard include/config/HAVE_RELIABLE_STACKTRACE) \
  /k/include/linux/page_ref.h \
    $(wildcard include/config/DEBUG_PAGE_REF) \
  /k/include/linux/memremap.h \
    $(wildcard include/config/DEVICE_PRIVATE) \
  /k/include/linux/cacheinfo.h \
    $(wildcard include/config/ACPI_PPTT) \
    $(wildcard include/config/ARCH_HAS_CPU_CACHE_ALIASING) \
  /k/include/linux/cpuhplock.h \
  /k/include/linux/iommu-debug-pagealloc.h \
    $(wildcard include/config/IOMMU_DEBUG_PAGEALLOC) \
  /k/include/linux/huge_mm.h \
    $(wildcard include/config/PGTABLE_HAS_HUGE_LEAVES) \
    $(wildcard include/config/PERSISTENT_HUGE_ZERO_FOLIO) \
  /k/include/linux/vmstat.h \
    $(wildcard include/config/VM_EVENT_COUNTERS) \
    $(wildcard include/config/DEBUG_TLBFLUSH) \
    $(wildcard include/config/PER_VMA_LOCK_STATS) \
  /k/include/linux/vm_event_item.h \
    $(wildcard include/config/BALLOON) \
    $(wildcard include/config/BALLOON_MIGRATION) \
  /k/arch/arm64/include/asm/pci.h \
  /k/include/linux/dma-mapping.h \
    $(wildcard include/config/DMA_API_DEBUG) \
    $(wildcard include/config/IOMMU_DMA) \
    $(wildcard include/config/DMA_NEED_SYNC) \
    $(wildcard include/config/NEED_DMA_MAP_STATE) \
  /k/include/linux/dma-direction.h \
  /k/include/asm-generic/pci.h \
  /k/include/media/media-devnode.h \
  /k/include/linux/poll.h \
  /k/include/uapi/linux/poll.h \
  /k/arch/arm64/include/generated/uapi/asm/poll.h \
  /k/include/uapi/asm-generic/poll.h \
  /k/include/uapi/linux/eventpoll.h \
  /k/include/linux/cdev.h \
  /k/include/linux/debugfs.h \
  /k/include/linux/seq_file.h \
  /k/include/linux/string_helpers.h \
  /k/include/linux/ctype.h \
  /k/include/linux/string_choices.h \
  /k/include/media/media-entity.h \
  /k/include/uapi/linux/media.h \
  /k/include/media/v4l2-device.h \
    $(wildcard include/config/VIDEO_V4L2_SUBDEV_API) \
  /k/include/media/v4l2-subdev.h \
  /k/include/uapi/linux/v4l2-subdev.h \
  /k/include/uapi/linux/v4l2-mediabus.h \
  /k/include/uapi/linux/media-bus-format.h \
  /k/include/media/v4l2-async.h \
  /k/include/media/v4l2-common.h \
    $(wildcard include/config/VIDEO_V4L2_I2C) \
    $(wildcard include/config/SPI) \
  /k/include/media/v4l2-dev.h \
  /k/include/linux/i2c.h \
    $(wildcard include/config/I2C) \
    $(wildcard include/config/I2C_SLAVE) \
    $(wildcard include/config/I2C_BOARDINFO) \
    $(wildcard include/config/I2C_MUX) \
  /k/include/linux/acpi.h \
    $(wildcard include/config/ACPI_TABLE_LIB) \
    $(wildcard include/config/ACPI_DEBUGGER) \
    $(wildcard include/config/LOONGARCH) \
    $(wildcard include/config/RISCV) \
    $(wildcard include/config/ACPI_PROCESSOR_CSTATE) \
    $(wildcard include/config/ACPI_HOTPLUG_CPU) \
    $(wildcard include/config/ACPI_HOTPLUG_IOAPIC) \
    $(wildcard include/config/X86_IO_APIC) \
    $(wildcard include/config/ACPI_WMI) \
    $(wildcard include/config/ACPI_THERMAL_LIB) \
    $(wildcard include/config/ACPI_HMAT) \
    $(wildcard include/config/ACPI_NUMA) \
    $(wildcard include/config/HIBERNATION) \
    $(wildcard include/config/ACPI_HOTPLUG_MEMORY) \
    $(wildcard include/config/ACPI_CONTAINER) \
    $(wildcard include/config/ACPI_GTDT) \
    $(wildcard include/config/ACPI_MRRM) \
    $(wildcard include/config/ACPI_EC) \
    $(wildcard include/config/GPIOLIB) \
    $(wildcard include/config/ACPI_TABLE_UPGRADE) \
    $(wildcard include/config/ACPI_WATCHDOG) \
    $(wildcard include/config/ACPI_SPCR_TABLE) \
    $(wildcard include/config/ACPI_GENERIC_GSI) \
    $(wildcard include/config/ACPI_LPIT) \
    $(wildcard include/config/ACPI_PROCESSOR_IDLE) \
    $(wildcard include/config/ACPI_PCC) \
    $(wildcard include/config/ACPI_FFH) \
  /k/include/linux/property.h \
  /k/include/linux/node.h \
    $(wildcard include/config/HMEM_REPORTING) \
  /k/include/acpi/acpi.h \
  /k/include/acpi/platform/acenv.h \
  /k/include/acpi/platform/acgcc.h \
  /k/include/acpi/platform/aclinux.h \
    $(wildcard include/config/ACPI_REDUCED_HARDWARE_ONLY) \
    $(wildcard include/config/ACPI_DEBUG) \
  /k/arch/arm64/include/asm/acenv.h \
  /k/include/acpi/acnames.h \
  /k/include/acpi/actypes.h \
  /k/include/acpi/acexcep.h \
  /k/include/acpi/actbl.h \
  /k/include/acpi/actbl1.h \
  /k/include/acpi/actbl2.h \
  /k/include/acpi/actbl3.h \
  /k/include/acpi/acrestyp.h \
  /k/include/acpi/platform/acenvex.h \
  /k/include/acpi/platform/aclinuxex.h \
  /k/include/acpi/platform/acgccex.h \
  /k/include/acpi/acoutput.h \
  /k/include/acpi/acpiosxf.h \
  /k/include/acpi/acpixf.h \
  /k/include/acpi/acconfig.h \
  /k/include/acpi/acbuffer.h \
  /k/include/acpi/acpi_numa.h \
  /k/include/linux/fw_table.h \
    $(wildcard include/config/CXL_BUS) \
  /k/include/acpi/acpi_bus.h \
    $(wildcard include/config/X86_ANDROID_TABLETS) \
    $(wildcard include/config/ACPI_SYSTEM_POWER_STATES_SUPPORT) \
    $(wildcard include/config/ACPI_SLEEP) \
  /k/include/acpi/acpi_drivers.h \
    $(wildcard include/config/ACPI_DOCK) \
  /k/include/acpi/acpi_io.h \
  /k/arch/arm64/include/asm/acpi.h \
    $(wildcard include/config/ACPI_APEI) \
  /k/include/linux/cpuidle.h \
    $(wildcard include/config/ARCH_NEEDS_CPU_IDLE_COUPLED) \
    $(wildcard include/config/CPU_IDLE) \
    $(wildcard include/config/ARCH_HAS_CPU_RELAX) \
  /k/include/linux/context_tracking.h \
    $(wildcard include/config/HAVE_CONTEXT_TRACKING_USER_OFFSTACK) \
    $(wildcard include/config/CONTEXT_TRACKING_USER_FORCE) \
  /k/include/linux/efi.h \
    $(wildcard include/config/X86_32) \
    $(wildcard include/config/EFI_ESRT) \
    $(wildcard include/config/EFI_SOFT_RESERVE) \
    $(wildcard include/config/EFI_CAPSULE_LOADER) \
    $(wildcard include/config/EFI_EMBEDDED_FIRMWARE) \
    $(wildcard include/config/LOAD_UEFI_KEYS) \
    $(wildcard include/config/XEN_EFI) \
  /k/include/linux/proc_fs.h \
    $(wildcard include/config/PROC_PID_ARCH_STATUS) \
  /k/include/linux/rtc.h \
    $(wildcard include/config/RTC_INTF_DEV_UIE_EMUL) \
    $(wildcard include/config/RTC_HCTOSYS_DEVICE) \
    $(wildcard include/config/RTC_NVMEM) \
    $(wildcard include/config/RTC_INTF_SYSFS) \
  /k/include/linux/nvmem-provider.h \
    $(wildcard include/config/NVMEM) \
  /k/include/linux/gpio/consumer.h \
    $(wildcard include/config/HTE) \
    $(wildcard include/config/GPIO_SYSFS) \
  /k/include/linux/gpio/defs.h \
  /k/include/uapi/linux/rtc.h \
  /k/include/linux/pstore.h \
    $(wildcard include/config/ARM_THUMB) \
  /k/include/linux/kmsg_dump.h \
  /k/include/linux/reboot.h \
  /k/include/uapi/linux/reboot.h \
  /k/arch/arm64/include/generated/asm/emergency-restart.h \
  /k/include/asm-generic/emergency-restart.h \
  /k/include/linux/memblock.h \
    $(wildcard include/config/ARCH_KEEP_MEMBLOCK) \
    $(wildcard include/config/HAVE_MEMBLOCK_PHYS_MAP) \
    $(wildcard include/config/MEMTEST) \
    $(wildcard include/config/MEMBLOCK_KHO_SCRATCH) \
  /k/arch/arm64/include/generated/asm/dma.h \
  /k/include/asm-generic/dma.h \
  /k/include/linux/psci.h \
    $(wildcard include/config/ARM_PSCI_FW) \
  /k/arch/arm64/include/asm/smp_plat.h \
  /k/include/linux/device-id/i2c.h \
  /k/include/linux/regulator/consumer.h \
    $(wildcard include/config/REGULATOR) \
  /k/include/linux/suspend.h \
    $(wildcard include/config/VT) \
    $(wildcard include/config/HIBERNATION_SNAPSHOT_DEV) \
    $(wildcard include/config/PM_SLEEP_DEBUG) \
    $(wildcard include/config/PM_AUTOSLEEP) \
  /k/include/linux/swap.h \
    $(wildcard include/config/THP_SWAP) \
  /k/include/linux/memcontrol.h \
    $(wildcard include/config/MEMCG_NMI_SAFETY_REQUIRES_ATOMIC) \
  /k/include/linux/cgroup.h \
    $(wildcard include/config/DEBUG_CGROUP_REF) \
    $(wildcard include/config/CGROUP_CPUACCT) \
    $(wildcard include/config/SOCK_CGROUP_DATA) \
    $(wildcard include/config/CGROUP_DATA) \
    $(wildcard include/config/CGROUP_BPF) \
  /k/include/uapi/linux/cgroupstats.h \
  /k/include/uapi/linux/taskstats.h \
  /k/include/linux/ns_common.h \
  /k/include/linux/ns/ns_common_types.h \
    $(wildcard include/config/IPC_NS) \
    $(wildcard include/config/NET_NS) \
    $(wildcard include/config/PID_NS) \
    $(wildcard include/config/TIME_NS) \
    $(wildcard include/config/UTS_NS) \
  /k/include/linux/ns/nstree_types.h \
  /k/include/uapi/linux/nsfs.h \
  /k/include/linux/nsproxy.h \
  /k/include/linux/user_namespace.h \
    $(wildcard include/config/INOTIFY_USER) \
    $(wildcard include/config/FANOTIFY) \
    $(wildcard include/config/BINFMT_MISC) \
    $(wildcard include/config/PERSISTENT_KEYRINGS) \
  /k/include/linux/rculist_nulls.h \
  /k/include/linux/kernel_stat.h \
  /k/include/linux/cgroup-defs.h \
    $(wildcard include/config/EXT_SUB_SCHED) \
    $(wildcard include/config/CGROUP_NET_CLASSID) \
    $(wildcard include/config/CGROUP_NET_PRIO) \
  /k/include/linux/u64_stats_sync.h \
  /k/arch/arm64/include/generated/asm/local64.h \
  /k/include/asm-generic/local64.h \
  /k/arch/arm64/include/generated/asm/local.h \
  /k/include/asm-generic/local.h \
  /k/include/linux/bpf-cgroup-defs.h \
    $(wildcard include/config/BPF_LSM) \
  /k/include/linux/psi_types.h \
  /k/include/linux/kthread.h \
  /k/include/linux/cgroup_subsys.h \
    $(wildcard include/config/CGROUP_DEVICE) \
    $(wildcard include/config/CGROUP_FREEZER) \
    $(wildcard include/config/CGROUP_PERF) \
    $(wildcard include/config/CGROUP_HUGETLB) \
    $(wildcard include/config/CGROUP_PIDS) \
    $(wildcard include/config/CGROUP_RDMA) \
    $(wildcard include/config/CGROUP_MISC) \
    $(wildcard include/config/CGROUP_DMEM) \
    $(wildcard include/config/CGROUP_DEBUG) \
  /k/include/linux/cgroup_namespace.h \
  /k/include/linux/cgroup_refcnt.h \
  /k/include/linux/page_counter.h \
  /k/include/linux/vmpressure.h \
  /k/include/linux/eventfd.h \
  /k/include/uapi/linux/eventfd.h \
  /k/include/linux/writeback.h \
  /k/include/linux/flex_proportions.h \
  /k/include/linux/backing-dev-defs.h \
  /k/include/linux/blk_types.h \
    $(wildcard include/config/FAIL_MAKE_REQUEST) \
    $(wildcard include/config/BLK_CGROUP_IOCOST) \
    $(wildcard include/config/BLK_INLINE_ENCRYPTION) \
    $(wildcard include/config/BLK_DEV_INTEGRITY) \
  /k/include/linux/bvec.h \
  /k/include/linux/highmem.h \
  /k/include/linux/cacheflush.h \
  /k/arch/arm64/include/asm/cacheflush.h \
  /k/include/linux/kgdb.h \
    $(wildcard include/config/HAVE_ARCH_KGDB) \
    $(wildcard include/config/KGDB) \
    $(wildcard include/config/KGDB_HONOUR_BLOCKLIST) \
  /k/include/linux/kprobes.h \
    $(wildcard include/config/KRETPROBE_ON_RETHOOK) \
    $(wildcard include/config/OPTPROBES) \
    $(wildcard include/config/KPROBES_ON_FTRACE) \
  /k/include/linux/ftrace.h \
    $(wildcard include/config/TRACER_SNAPSHOT) \
    $(wildcard include/config/HAVE_FUNCTION_GRAPH_FREGS) \
    $(wildcard include/config/FUNCTION_TRACER) \
    $(wildcard include/config/HAVE_DYNAMIC_FTRACE_WITH_ARGS) \
    $(wildcard include/config/HAVE_FTRACE_REGS_HAVING_PT_REGS) \
    $(wildcard include/config/HAVE_REGS_AND_STACK_ACCESS_API) \
    $(wildcard include/config/DYNAMIC_FTRACE_WITH_REGS) \
    $(wildcard include/config/DYNAMIC_FTRACE_WITH_ARGS) \
    $(wildcard include/config/DYNAMIC_FTRACE_WITH_DIRECT_CALLS) \
    $(wildcard include/config/DYNAMIC_FTRACE_WITH_JMP) \
    $(wildcard include/config/STACK_TRACER) \
    $(wildcard include/config/DYNAMIC_FTRACE_WITH_CALL_OPS) \
    $(wildcard include/config/FRAME_POINTER) \
    $(wildcard include/config/FUNCTION_GRAPH_RETVAL) \
    $(wildcard include/config/FTRACE_SYSCALLS) \
  /k/include/linux/trace_recursion.h \
    $(wildcard include/config/FTRACE_RECORD_RECURSION) \
    $(wildcard include/config/FTRACE_VALIDATE_RCU_IS_WATCHING) \
  /k/include/linux/trace_clock.h \
  /k/arch/arm64/include/generated/asm/trace_clock.h \
  /k/include/asm-generic/trace_clock.h \
  /k/include/linux/kallsyms.h \
    $(wildcard include/config/KALLSYMS_ALL) \
  /k/include/linux/ptrace.h \
  /k/include/linux/pid_namespace.h \
    $(wildcard include/config/MEMFD_CREATE) \
  /k/include/uapi/linux/ptrace.h \
  /k/include/linux/seccomp.h \
    $(wildcard include/config/HAVE_ARCH_SECCOMP_FILTER) \
    $(wildcard include/config/SECCOMP_FILTER) \
    $(wildcard include/config/CHECKPOINT_RESTORE) \
    $(wildcard include/config/SECCOMP_CACHE_DEBUG) \
  /k/include/uapi/linux/seccomp.h \
  /k/arch/arm64/include/asm/seccomp.h \
  /k/arch/arm64/include/generated/asm/unistd_compat_32.h \
  /k/include/asm-generic/seccomp.h \
  /k/include/uapi/linux/unistd.h \
  /k/arch/arm64/include/asm/unistd.h \
  /k/arch/arm64/include/generated/uapi/asm/unistd_64.h \
  /k/arch/arm64/include/asm/ftrace.h \
  /k/include/linux/compat.h \
    $(wildcard include/config/ARCH_HAS_SYSCALL_WRAPPER) \
    $(wildcard include/config/X86_X32_ABI) \
    $(wildcard include/config/COMPAT_OLD_SIGACTION) \
    $(wildcard include/config/ODD_RT_SIGACTION) \
  /k/include/linux/sem.h \
  /k/include/uapi/linux/sem.h \
  /k/include/linux/ipc.h \
  /k/include/uapi/linux/ipc.h \
  /k/arch/arm64/include/generated/uapi/asm/ipcbuf.h \
  /k/include/uapi/asm-generic/ipcbuf.h \
  /k/arch/arm64/include/generated/uapi/asm/sembuf.h \
  /k/include/uapi/asm-generic/sembuf.h \
  /k/include/linux/socket.h \
  /k/arch/arm64/include/generated/uapi/asm/socket.h \
  /k/include/uapi/asm-generic/socket.h \
  /k/arch/arm64/include/generated/uapi/asm/sockios.h \
  /k/include/uapi/asm-generic/sockios.h \
  /k/include/uapi/linux/sockios.h \
  /k/include/linux/uio.h \
    $(wildcard include/config/ARCH_HAS_COPY_MC) \
  /k/include/uapi/linux/uio.h \
  /k/include/uapi/linux/socket.h \
  /k/include/uapi/linux/if.h \
  /k/include/uapi/linux/libc-compat.h \
  /k/include/uapi/linux/hdlc/ioctl.h \
  /k/include/uapi/linux/aio_abi.h \
  /k/arch/arm64/include/asm/syscall_wrapper.h \
  /k/include/linux/ftrace_regs.h \
  /k/include/linux/objpool.h \
  /k/include/linux/rethook.h \
  /k/arch/arm64/include/asm/kprobes.h \
  /k/include/asm-generic/kprobes.h \
  /k/arch/arm64/include/asm/kgdb.h \
  /k/include/asm-generic/cacheflush.h \
  /k/include/linux/kmsan.h \
  /k/include/linux/highmem-internal.h \
  /k/include/linux/folio_batch.h \
  /k/include/linux/bio.h \
    $(wildcard include/config/BLK_DEV_ZONED) \
  /k/include/linux/mempool.h \
  /k/include/linux/pagemap.h \
  /k/include/linux/hugetlb_inline.h \
  /k/include/uapi/linux/mempolicy.h \
  /k/include/linux/freezer.h \
  /k/include/uapi/regulator/regulator.h \
  /k/include/linux/rtmutex.h \
    $(wildcard include/config/DEBUG_RT_MUTEXES) \
  /k/include/linux/irqdomain.h \
    $(wildcard include/config/IRQ_DOMAIN_NOMAP) \
  /k/include/linux/irqdomain_defs.h \
  /k/include/linux/of.h \
    $(wildcard include/config/OF_DYNAMIC) \
    $(wildcard include/config/SPARC) \
    $(wildcard include/config/OF_PROMTREE) \
    $(wildcard include/config/OF_KOBJ) \
    $(wildcard include/config/OF_NUMA) \
    $(wildcard include/config/OF_OVERLAY) \
  /k/include/uapi/linux/i2c.h \
  /k/include/linux/spi/spi.h \
    $(wildcard include/config/SPI_SLAVE) \
    $(wildcard include/config/SPI_MASTER) \
  /k/include/linux/device-id/spi.h \
  /k/include/uapi/linux/spi/spi.h \
  /k/include/media/v4l2-fh.h \
  /k/include/media/v4l2-mediabus.h \
  /k/include/media/v4l2-event.h \
  /k/include/media/v4l2-ioctl.h \
  /k/include/media/v4l2-mem2mem.h \
  /k/include/media/videobuf2-v4l2.h \
  /k/include/media/videobuf2-core.h \
  /k/include/linux/dma-buf.h \
  /k/include/linux/iosys-map.h \
  /k/include/linux/file.h \
  /k/include/linux/dma-fence.h \
  /k/include/linux/pci-p2pdma.h \
  /k/include/media/frame_vector.h \
  /k/include/media/videobuf2-dma-contig.h \
  enc/compat.h \
  /k/include/linux/clk.h \
    $(wildcard include/config/COMMON_CLK) \
    $(wildcard include/config/HAVE_CLK_PREPARE) \
    $(wildcard include/config/HAVE_CLK) \
  /k/include/linux/vmalloc.h \
    $(wildcard include/config/HAVE_ARCH_HUGE_VMALLOC) \
  /k/arch/arm64/include/asm/vmalloc.h \
  /k/include/linux/regmap.h \
    $(wildcard include/config/REGMAP) \
  /k/include/linux/delay.h \
  /k/arch/arm64/include/generated/asm/delay.h \
  /k/include/asm-generic/delay.h \
  /k/include/linux/iopoll.h \
  /k/include/linux/reset.h \
    $(wildcard include/config/RESET_CONTROLLER) \
  /k/include/linux/soc/amlogic/meson-canvas.h \
  enc/hcodec_regs.h \
  enc/encoder.h \
    $(wildcard include/config/AMLOGIC_MEDIA_GE2D) \

enc/venc_v4l2.o: $(deps_enc/venc_v4l2.o)

$(deps_enc/venc_v4l2.o):
