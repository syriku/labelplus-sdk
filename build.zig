const std = @import("std");

//======================================================================================================================
// Shared and static libraries
//======================================================================================================================
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const com = b.dependency("zig_com_sdk", .{ .target = target, .optimize = optimize });
    const sdk = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{.{ .name = "com", .module = com.module("com") }},
    });

    const shared = b.addLibrary(.{
        .name = "labelplus_sdk",
        .linkage = .dynamic,
        .root_module = sdk,
        // The self-hosted ELF linker does not apply the version script in Zig 0.17.1.
        .use_llvm = if (target.result.ofmt == .elf) true else null,
        .use_lld = if (target.result.ofmt == .elf) true else null,
        .win32_module_definition = b.path("src/labelplus_sdk.def"),
    });
    if (target.result.os.tag == .windows) shared.dll_export_fns = false;
    if (target.result.ofmt == .elf) shared.setVersionScript(b.path("src/labelplus_sdk.map"));
    const static = b.addLibrary(.{ .name = "labelplus_sdk", .linkage = .static, .root_module = sdk });
    static.bundle_compiler_rt = true;
    static.installHeader(b.path("include/labelplus_sdk.h"), "labelplus_sdk.h");
    b.installArtifact(static);
    b.installFile("LICENSE", "share/labelplus_sdk/LICENSE");
    b.installFile("THIRD_PARTY_LICENSES.md", "share/labelplus_sdk/THIRD_PARTY_LICENSES.md");
    if (target.result.os.tag == .windows) {
        // The static archive and the default import library would otherwise share the same name.
        b.getInstallStep().dependOn(&b.addInstallArtifact(shared, .{ .implib_dir = .disabled }).step);
        b.getInstallStep().dependOn(&b.addInstallLibFile(shared.getEmittedImplib(), "labelplus_sdk.dll.lib").step);
    } else {
        b.installArtifact(shared);
    }

    const unit = b.addTest(.{ .root_module = sdk });
    const tests = b.step("test", "Run Zig and native C/C++ compatibility tests");
    tests.dependOn(&b.addRunArtifact(unit).step);
    const native = b.step("test-abi", "Run the C/C++ tests against the shared library");
    tests.dependOn(native);

    inline for (.{ "abi.c", "cpp.cpp" }) |source| {
        const mod = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true });
        mod.addIncludePath(b.path("include"));
        mod.addCMacro("LP_SDK_SHARED", "1");
        mod.addCSourceFile(.{ .file = b.path("tests/" ++ source) });
        mod.linkLibrary(shared);
        const exe = b.addExecutable(.{ .name = comptime "test-" ++ std.fs.path.stem(source), .root_module = mod });
        if (target.result.os.tag == .windows) exe.stack_size = 1024 * 1024;
        native.dependOn(&b.addRunArtifact(exe).step);
    }
}
