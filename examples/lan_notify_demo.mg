// ============================================================================
// lan_notify_demo.mg — Headless LAN notification sender
// ============================================================================
// Build: ./magc examples/lan_notify_demo.mg -o /tmp/lan_notify_demo
// Run:   /tmp/lan_notify_demo "<shared-token>" [port]
//        /tmp/lan_notify_demo "change-this-secret" 8765
//
// No GUI window is needed. The loop polls the non-blocking sink and emits one
// demo notification every 3 seconds so you can test the Android client.
// ============================================================================

use "notification.mg";
use "string.mg";

extern fn sleep_ms(int ms) -> void;
extern fn print_str(string s) -> void;

fn main(int argc, char** argv) -> int {
    string token = "change-this-secret";
    int port = 8765;
    if (argc > 1) { token = argv[1]; }
    if (argc > 2) { port = str_to_int(argv[2]); }

    notify_init(860, 520);
    notify_set_app_name("Magnetar LAN");

    if (!notify_lan_enable(port, token)) {
        print_str("Failed to bind TCP port. Is it already in use?\n");
        return 1;
    }
    print_str("LAN notification sink listening on 0.0.0.0:");
    print(port);
    print_str("  (token: ");
    print_str(token);
    print_str(")\n");
    print_str("Connect the Android app, then watch notifications arrive.\n");

    int n = 0;
    while (true) {
        notify_lan_poll();
        if (n % 30 == 0 && notify_lan_clients() > 0) {
            int round = n / 30;
            if (round % 3 == 0) {
                notify_info(str_concat("LAN test #", int_to_str(round + 1)), "Low urgency packet from Linux.");
            } else if (round % 3 == 1) {
                notify_success("Task finished", "Build completed on the Linux machine.");
            } else {
                notify_error("Disk warning", "Only 12% free space remains.");
            }
        }
        n = n + 1;
        sleep_ms(100);
    }
    notify_shutdown();
    return 0;
}
