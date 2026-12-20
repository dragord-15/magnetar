// ============================================================================
// Magnetar Demonstration Application
// Uses multiple fixed/security-enhanced libraries from the standard library
// ============================================================================

// Core library imports
use "lib/string.mg";
use "lib/file.mg";
use "lib/process.mg";
use "lib/http.mg";
use "lib/crypto.mg";
use "lib/random.mg";
use "lib/security/sanitizer.mg";
use "lib/agent.mg";

// ============================================================================
// 1. Secure HTTP Client Demo
// ============================================================================

fn demo_secure_http() -> void {
    print("[Demo] Secure HTTP Client Test\n");
    print("\n");

    // Test HTTP GET with verify_tls=true (now actually verifies certificates)
    resp = http_get("https://www.example.com");
    print("Status: "); print_int(resp.status_code); print("\n");

    if (resp.error != "") {
        print("Error: "); print(resp.error); print("\n");
    } else {
        // Print first 200 chars of body
        body_str = resp.body_data;
        print("Response length: "); print_int(len(body_str)); print("\n");
        if (len(body_str) > 200) {
            print("Body (first 200): "); print(_http_slice(body_str, 0, 200)); print("\n");
        } else {
            print("Body: "); print(body_str); print("\n");
        }
    }

    print("\n---\n");
}

// ============================================================================
// 2. Path Traversal Prevention Demo
// ============================================================================

fn demo_path_traversal_prevention() -> void {
    print("[Demo] Path Traversal Prevention Test\n");
    print("\n");

    // These should be blocked by is_path_traversal_attempt
    test_paths[0] = "/etc/passwd";
    test_paths[1] = "/home/user/../etc/passwd";
    test_paths[2] = "/var/log/../../../etc/shadow";
    test_paths[3] = "safe_filename.txt";
    test_paths[4] = "./safe_file.txt";

    for (i = 0; i < 5; i = i + 1) {
        path = test_paths[i];
        is_traversal = is_path_traversal_attempt(path);
        print("Path: "); print(path); print(" -> Traversal: ");
        if (is_traversal) {
            print("BLOCKED ✓\n");
        } else {
            print("ALLOWED (may be unsafe)\n");
        }
    }

    print("\n---\n");
}

// ============================================================================
// 3. Secure Random & Token Generation Demo
// ============================================================================

fn demo_secure_random() -> void {
    print("[Demo] Secure Random & Token Test\n");
    print("\n");

    // Generate secure token
    token = crypto_rng_hex(16);
    print("Secure token (32 hex chars): "); print(token); print("\n");

    // Generate UUID-like token
    uuid = crypto_rng_hex(16);
    print("UUID-style token: "); print(uuid); print("\n");

    // Generate random integer
    rand_val = rand_int() % 100;
    print("Random value 0-99: "); print_int(rand_val); print("\n");

    // Generate float random
    rand_float = rand_float();
    print("Random float 0-1: "); print_float(rand_float); print("\n");

    print("\n---\n");
}

// ============================================================================
// 4. Agent Capabilities Demo
// ============================================================================

fn demo_agent_capabilities() -> void {
    print("[Demo] Agent Capabilities Test\n");
    print("\n");

    // Classify a task
    task_type = falcon_agent_classify_task("compile magnetar program hello.mg -o hello");
    print("Task type for compile request: "); print_int(task_type); print("\n");

    // Create a simple Debian package skeleton
    result = agent_create_debian_package("test-app", "1.0.0", "amd64", "Test application package");
    print("Debian package creation result: "); print(result); print("\n");

    print("\n---\n");
}

// ============================================================================
// 5. DNS Resolution Demo (with safe servers)
// ============================================================================

fn demo_dns_resolution() -> void {
    print("[Demo] DNS Resolution Test\n");
    print("\n");

    // Test DNS resolution (may fail without network, but should not crash)
    result = dns_resolve("example.com");
    print("DNS result for example.com: "); print_ipv4_addr(result); print("\n");

    // Test with provided servers (bypass defaults)
    result2 = dns_resolve("example.com", 8, 8, 8, 8);  // Google DNS
    print("DNS with Google server: "); print_ipv4_addr(result2); print("\n");

    print("\n---\n");
}

// ============================================================================
// 6. Cryptographic Operations Demo
// ============================================================================

fn demo_crypto_ops() -> void {
    print("[Demo] Cryptographic Operations Test\n");
    print("\n");

    // Generate secure random bytes
    buf = alloc<char>(16);
    bytes_read = crypto_rng_bytes(buf, 16);
    print("Random bytes: ");
    for (i = 0; i < bytes_read; i = i + 1) {
        print_int(cast<int>(buf[i])); print(" ");
    }
    print("\n");

    // HMAC-SHA256 demonstration
    key = "secret-key-123";
    message = "important-message";
    tag = crypto_hmac_sha256_hex(key, message);
    print("HMAC-SHA256 tag: "); print(tag); print("\n");

    // Verify the tag
    verify = crypto_hmac_sha256_hex(key, message);  // This would need compare func
    print("HMAC verified: concept only\n");

    print("\n---\n");
}

// ============================================================================
// 7. File Operations Demo (with path traversal protection)
// ============================================================================

fn demo_secure_file_ops() -> void {
    print("[Demo] Secure File Operations Test\n");
    print("\n");

    // Test path traversal blocking
    safe_path = "docs/readme.txt";
    unsafe_path = "/etc/passwd";
    traversal_path = "/home/user/../../etc/shadow";

    print("Safe path 'docs/readme.txt': ");
    if (!is_path_traversal_attempt(safe_path)) {
        print("OK (not a traversal)\n");
    } else {
        print("BLOCKED\n");
    }

    print("Unsafe path '/etc/passwd': ");
    if (is_path_traversal_attempt(unsafe_path)) {
        print("BLOCKED ✓\n");
    } else {
        print("ALLOWED (should be blocked)\n");
    }

    print("Traversal path '/home/user/../../etc/shadow': ");
    if (is_path_traversal_attempt(traversal_path)) {
        print("BLOCKED ✓\n");
    } else {
        print("ALLOWED (should be blocked)\n");
    }

    print("\n---\n");
}

// ============================================================================
// Main Entry Point
// ============================================================================

fn main() -> void {
    print("========================================\n");
    print("Magnetar Security-Enhanced Demo App\n");
    print("========================================\n");
    print("\n");

    demo_secure_http();
    demo_path_traversal_prevention();
    demo_secure_random();
    demo_agent_capabilities();
    demo_dns_resolution();
    demo_crypto_ops();
    demo_secure_file_ops();

    print("\n");
    print("=== Demo Complete ===\n");
}