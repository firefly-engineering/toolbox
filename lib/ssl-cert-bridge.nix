{ lib }:

let
  # A TLS server on loopback whose certificate a throwaway CA signed. It logs
  # each path it serves, so a logged path proves the client trusted the CA, and
  # each connection it accepts, so a client that then distrusts it is seen to
  # have tried. (Under TLS 1.3 the server's side of the handshake completes
  # before the client rejects the certificate, so a refusal cannot be logged.)
  server = builtins.toFile "ssl-cert-bridge-server.py" ''
    import http.server, json, ssl, sys
    cert, key, portfile = sys.argv[1:4]
    class H(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            sys.stderr.write("HIT %s\n" % self.path); sys.stderr.flush()
            if self.path.endswith("/config.json"):
                body = json.dumps({"dl": "https://localhost:%d/dl" % port}).encode()
            elif self.path.startswith("/simple/"):
                body = b"<!DOCTYPE html><html><body></body></html>"
            else:
                self.send_response(404); self.send_header("Content-Length", "0"); self.end_headers(); return
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers(); self.wfile.write(body)
        def log_message(self, *a): pass
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(cert, key)
    class S(http.server.HTTPServer):
        def get_request(self):
            sock, addr = self.socket.accept()
            sys.stderr.write("CONN\n"); sys.stderr.flush()
            try:
                return ctx.wrap_socket(sock, server_side=True), addr
            except OSError:
                sock.close(); raise
    s = S(("127.0.0.1", 0), H)
    port = s.server_address[1]
    with open(portfile, "w") as f:
        f.write(str(port))
    s.serve_forever()
  '';
in
{
  # Wrappers for the executables of `package` that ignore SSL_CERT_FILE but
  # read a CA file from their own variable `var`. Each wrapper sets `var` to
  # SSL_CERT_FILE when that is set and the caller has not set `var` (an empty
  # value counts as set), then execs
  # the real executable. The value is read when the tool runs, so a bundle
  # whose path changes per run (a TLS-intercepting proxy's) still reaches it.
  #
  # Put the result before `package` on PATH. It is a wrapper, not shell
  # environment, because some consumers take only PATH from a devshell and
  # never run its hooks (quartermaster, toolbox#10).
  #
  # `executables` are glob patterns under `package`/bin, matched at build time
  # so a versioned name (pip3.13) follows the toolchain. A pattern that matches
  # nothing fails the build rather than bridging nothing.
  sslCertBridge =
    {
      pkgs,
      package,
      var,
      executables,
    }:
    pkgs.runCommand "${package.name}-ssl-cert-bridge"
      {
        nativeBuildInputs = [ pkgs.makeWrapper ];
      }
      ''
        mkdir -p $out/bin
        for pattern in ${lib.escapeShellArgs executables}; do
          matched=
          for exe in ${package}/bin/$pattern; do
            [ -e "$exe" ] || continue
            matched=1
            makeWrapper "$exe" "$out/bin/$(basename "$exe")" \
              --run 'if [ -n "''${SSL_CERT_FILE:-}" ] && [ -z "''${${var}+x}" ]; then export ${var}="$SSL_CERT_FILE"; fi'
          done
          [ -n "$matched" ] || { echo "no executable matches $pattern in ${package}/bin"; exit 1; }
        done
      '';

  # Checks that `cargo` and `pip`, resolved through `path` (a shell's packages,
  # in PATH order), trust the file SSL_CERT_FILE names, and that a caller's own
  # CA variable still wins. Running them from store paths with no shell hook is
  # how a consumer uses the shell's closure without entering it.
  checkSslCertBridge =
    {
      pkgs,
      path,
    }:
    pkgs.runCommand "check-ssl-cert-bridge"
      {
        nativeBuildInputs = [
          pkgs.openssl
          pkgs.python3
        ];
        __darwinAllowLocalNetworking = true;
      }
      ''
        export PATH=${lib.makeBinPath path}:$PATH
        export HOME=$TMPDIR
        cd $TMPDIR
        openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 1 -subj "/CN=ssl-cert-bridge CA" 2>/dev/null
        openssl req -newkey rsa:2048 -nodes -keyout srv.key -out srv.csr -subj "/CN=localhost" 2>/dev/null
        printf 'subjectAltName=DNS:localhost,IP:127.0.0.1\nbasicConstraints=CA:FALSE\nextendedKeyUsage=serverAuth\n' > ext
        openssl x509 -req -in srv.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out srv.pem -days 1 -extfile ext 2>/dev/null
        # A second CA, unrelated to the server's, for the caller's own variable.
        openssl req -x509 -newkey rsa:2048 -nodes -keyout other.key -out other.pem -days 1 -subj "/CN=unrelated CA" 2>/dev/null

        python3 -I ${server} srv.pem srv.key port 2> hits &
        server=$!
        trap 'kill $server' EXIT
        for _ in $(seq 50); do [ -s port ] && break; sleep 0.1; done
        port=$(cat port)

        export SSL_CERT_FILE=$TMPDIR/ca.pem
        export CARGO_HOME=$TMPDIR/cargo
        export CARGO_REGISTRIES_T_INDEX=sparse+https://localhost:$port/index/
        export CARGO_NET_RETRY=0 CARGO_HTTP_TIMEOUT=10
        export PIP_RETRIES=0 PIP_TIMEOUT=10
        unset CARGO_HTTP_CAINFO REQUESTS_CA_BUNDLE

        hit() { grep -qx "HIT $1" hits; }
        conns() { grep -cx CONN hits || true; }
        fail() { echo "FAIL: $1"; cat log; exit 1; }

        # Each tool asks for a path the other case never does, so a logged
        # path belongs to exactly one run.
        cargo search foo --registry t > log 2>&1 || true
        hit /index/config.json || fail "cargo does not trust SSL_CERT_FILE"

        pip download --no-cache-dir -d dl --index-url https://localhost:$port/simple/ foo > log 2>&1 || true
        hit /simple/foo/ || fail "pip does not trust SSL_CERT_FILE"

        # A caller's own variable, naming an unrelated CA, must win over the
        # bridge: the client connects, then refuses the server's certificate.
        # Only darwin has bridges; on Linux pip trusts SSL_CERT_FILE over
        # REQUESTS_CA_BUNDLE by itself, which is not ours to test.
        ${lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
          export CARGO_REGISTRIES_T_INDEX=sparse+https://localhost:$port/caller/
          before=$(conns)
          CARGO_HTTP_CAINFO=$TMPDIR/other.pem cargo search foo --registry t > log 2>&1 || true
          hit /caller/config.json && fail "cargo overrode the caller's CARGO_HTTP_CAINFO"
          [ "$(conns)" -gt "$before" ] || fail "cargo never reached the server with the caller's CARGO_HTTP_CAINFO"

          before=$(conns)
          REQUESTS_CA_BUNDLE=$TMPDIR/other.pem pip download --no-cache-dir -d dl --index-url https://localhost:$port/caller/ foo > log 2>&1 || true
          hit /caller/foo/ && fail "pip overrode the caller's REQUESTS_CA_BUNDLE"
          [ "$(conns)" -gt "$before" ] || fail "pip never reached the server with the caller's REQUESTS_CA_BUNDLE"
        ''}

        # Go needs no wrapper: since 1.27 crypto/x509 loads SSL_CERT_FILE on
        # darwin too, for the go command and for any program whose module
        # declares go 1.27 or later (GODEBUG x509sslcertoverrideplatform).
        export GOPATH=$TMPDIR/gopath GOCACHE=$TMPDIR/gocache GOTOOLCHAIN=local GOSUMDB=off GOFLAGS=-modcacherw
        mkdir client && cd client
        printf 'module client\n\ngo 1.27\n' > go.mod
        GOPROXY=https://localhost:$port/goproxy/ go mod download example.com/foo@v1.0.0 > ../log 2>&1 || true
        cd ..
        hit /goproxy/example.com/foo/@v/v1.0.0.info || fail "go does not trust SSL_CERT_FILE"

        cat > client/main.go <<'EOF'
        package main

        import (
        	"net/http"
        	"os"
        )

        func main() {
        	if _, err := http.Get(os.Args[1]); err != nil {
        		println(err.Error())
        		os.Exit(1)
        	}
        }
        EOF
        (cd client && go build -o ../go-client .) > log 2>&1 || fail "go build"
        ./go-client https://localhost:$port/go-client/ > log 2>&1 || true
        hit /go-client/ || fail "a program built with go does not trust SSL_CERT_FILE"

        touch $out
      '';
}
