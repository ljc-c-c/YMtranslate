// electron-builder afterPack hook: writes the app icon and version info into YMtranslate.exe
// with resedit (pure JS), so a Windows build made on macOS/Linux needs no Wine.
const fs = require('fs');
const path = require('path');
const { Arch } = require('builder-util');

function checkMachine(file, machine) {
  const fd = fs.openSync(file, 'r');
  try {
    const dos = Buffer.alloc(64);
    const pe = Buffer.alloc(6);
    if (fs.readSync(fd, dos, 0, dos.length, 0) !== dos.length || dos.toString('ascii', 0, 2) !== 'MZ' ||
        fs.readSync(fd, pe, 0, pe.length, dos.readUInt32LE(0x3c)) !== pe.length || pe.readUInt32LE(0) !== 0x4550 ||
        pe.readUInt16LE(4) !== machine) {
      throw new Error(`Incorrect Windows binary architecture: ${file}`);
    }
  } finally {
    fs.closeSync(fd);
  }
}

exports.default = async function afterPack(context) {
  if (context.electronPlatformName !== 'win32') return;
  const ResEdit = await import('resedit');
  const R = ResEdit.default || ResEdit;
  const pkg = context.packager.appInfo;
  const exe = path.join(context.appOutDir, `${pkg.productFilename}.exe`);
  const arch = Arch[context.arch];
  const machine = { x64: 0x8664, arm64: 0xaa64 }[arch];
  if (!machine) throw new Error(`Unsupported Windows architecture: ${arch}`);
  const modules = path.join(context.appOutDir, 'resources', 'app.asar.unpacked', 'node_modules');
  const ort = path.join(modules, 'onnxruntime-node', 'bin', 'napi-v6', 'win32', arch);
  for (const file of [exe, path.join(ort, 'onnxruntime_binding.node'), path.join(ort, 'onnxruntime.dll'),
    path.join(modules, 'uiohook-napi', 'prebuilds', `win32-${arch}`, 'uiohook-napi.node'),
    path.join(modules, 'koffi', 'build', 'koffi', `win32_${arch}`, 'koffi.node')]) {
    checkMachine(file, machine);
  }

  // ONNX Runtime can crash with the older MSVC runtime present on some ARM64 systems.
  // Node loads native dependencies from the add-on's directory on Windows.
  if (arch === 'arm64') {
    const runtimeDir = path.join(__dirname, '..', 'build', 'vc-runtime', arch);
    for (const name of ['msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_atomic_wait.dll', 'vcruntime140.dll']) {
      const file = path.join(runtimeDir, name);
      checkMachine(file, machine);
      fs.copyFileSync(file, path.join(ort, name));
    }
  }
  const data = fs.readFileSync(exe);
  const executable = R.NtExecutable.from(data, { ignoreCert: true });
  const res = R.NtExecutableResource.from(executable);
  const iconFile = R.Data.IconFile.from(fs.readFileSync(path.join(__dirname, '..', 'build', 'icon.ico')));
  const groups = R.Resource.IconGroupEntry.fromEntries(res.entries);
  const groupID = groups.length ? groups[0].id : 1;
  const lang = groups.length ? groups[0].lang : 1033;
  R.Resource.IconGroupEntry.replaceIconsForResource(res.entries, groupID, lang, iconFile.icons.map((i) => i.data));

  const versions = R.Resource.VersionInfo.fromEntries(res.entries);
  const vi = versions[0] || R.Resource.VersionInfo.createEmpty();
  const [major, minor, patch] = pkg.version.split('.').map((n) => Number(n) || 0);
  vi.setFileVersion(major, minor, patch, 0, 1033);
  vi.setProductVersion(major, minor, patch, 0, 1033);
  vi.setStringValues({ lang: 1033, codepage: 1200 }, {
    FileDescription: 'YMtranslate',
    ProductName: 'YMtranslate',
    CompanyName: 'YMtranslate',
    LegalCopyright: 'GPL-3.0, based on Easydict',
    OriginalFilename: `${pkg.productFilename}.exe`,
    InternalName: 'YMtranslate',
    FileVersion: pkg.version,
    ProductVersion: pkg.version,
  });
  vi.outputToResourceEntries(res.entries);
  res.outputResource(executable);
  fs.writeFileSync(exe, Buffer.from(executable.generate()));
};
