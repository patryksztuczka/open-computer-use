import { mkdir, writeFile, readdir } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const root = fileURLToPath(new URL('..', import.meta.url));
const bundle = path.join(root, 'build/Open Computer Use.app');
await mkdir(path.join(bundle, 'Contents/MacOS'), { recursive: true });
await writeFile(path.join(bundle, 'Contents/Info.plist'), `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.opencomputeruse.helper</string>
<key>CFBundleName</key><string>Open Computer Use</string>
<key>CFBundleExecutable</key><string>open-computer-use-native</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSScreenCaptureUsageDescription</key><string>Capture the app window requested by your agent.</string>
</dict></plist>`);
execFileSync('xcrun', ['swiftc', '-O', '-parse-as-library', '-swift-version', '5',
  '-target', `${process.arch === 'arm64' ? 'arm64' : 'x86_64'}-apple-macosx14.0`,
  ...(await readdir(path.join(root, 'native'))).filter(f => f.endsWith('.swift')).map(f => path.join(root, 'native', f)),
  '-o', path.join(bundle, 'Contents/MacOS/open-computer-use-native')], { stdio: 'inherit' });
execFileSync('codesign', ['--force', '--sign', '-', '--identifier', 'dev.opencomputeruse.helper', bundle], { stdio: 'inherit' });
console.log(`Built ${bundle}`);
