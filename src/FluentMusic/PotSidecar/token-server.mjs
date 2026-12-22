// Starts the vendored WebPO token server and exits with the app (stdin pipe closes).
import './server.js';

process.stdin.resume();
process.stdin.on('end', () => process.exit(0));
process.stdin.on('close', () => process.exit(0));
if (process.env.FM_EXIT_ON_STDIN_EOF !== '1') {
    // standalone run: keep stdin from ending the process on EOF
    process.stdin.removeAllListeners('end');
    process.stdin.removeAllListeners('close');
}
