import { NativeClient } from '../src/native-client.mjs';
const native = new NativeClient();
try {
  console.log(JSON.stringify(await native.call('permissions', { request: process.argv.includes('--request') }), null, 2));
  console.log(JSON.stringify(await native.call('list_apps'), null, 2));
} finally { native.close(); }
