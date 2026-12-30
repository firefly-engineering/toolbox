"""Run with: python3 -m unittest discover .github/scripts"""

import http.client
import http.server
import threading
import unittest
from unittest import mock

from cache_gaps import find_gaps, read_jobs, substituter_lookup


def store_path(name):
    """A store path whose hash part is derived from its (short) name."""
    return f"/nix/store/{name.rjust(32, '0')}-{name}"


def narinfo_path(name):
    return f"/{name.rjust(32, '0')}.narinfo"


def job(attr, *outputs):
    return {
        "attr": attr,
        "drvPath": store_path(attr) + ".drv",
        "outputs": {f"out{i}": store_path(o) for i, o in enumerate(outputs)},
    }


def closure_of(graph):
    """A lookup over {name: [referenced names]}; an absent name is a missing path."""
    known = {
        store_path(n): [store_path(r) for r in refs] for n, refs in graph.items()
    }
    return known.get


class FindGaps(unittest.TestCase):
    def test_complete_closures_have_no_gaps(self):
        lookup = closure_of({"tool": ["lib", "tool"], "lib": []})
        self.assertEqual(find_gaps([job("a", "tool")], lookup), [])

    def test_missing_output(self):
        jobs = [job("a", "tool"), job("b", "gone")]
        [(gap, missing)] = find_gaps(jobs, closure_of({"tool": []}))
        self.assertEqual((gap["attr"], missing), ("b", [store_path("gone")]))

    def test_any_missing_output_of_a_job_is_a_gap(self):
        [(_, missing)] = find_gaps([job("a", "tool", "doc")], closure_of({"tool": []}))
        self.assertEqual(missing, [store_path("doc")])

    def test_missing_transitive_reference(self):
        lookup = closure_of({"bundle": ["tool"], "tool": ["lib"], "other": []})
        [(gap, missing)] = find_gaps([job("a", "bundle"), job("b", "other")], lookup)
        self.assertEqual((gap["attr"], missing), ("a", [store_path("lib")]))

    def test_attributes_sharing_a_derivation_are_one_gap(self):
        first, second = job("tool", "gone"), job("tool", "gone") | {"attr": "tool-1"}
        self.assertEqual(len(find_gaps([first, second], closure_of({}))), 1)


class ReadJobs(unittest.TestCase):
    def test_evaluation_error_is_not_ignored(self):
        with self.assertRaisesRegex(SystemExit, "broken.*boom"):
            read_jobs(['{"attr": "broken", "error": "boom"}'])

    def test_no_jobs_is_an_error(self):
        with self.assertRaises(SystemExit):
            read_jobs([])


class SubstituterLookup(unittest.TestCase):
    def serve(self, responses):
        """Serve {request path: (status, body)}; returns the URL and the requests seen."""
        seen = []

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                path, _, query = self.path.partition("?")
                seen.append((path, query))
                status, body = responses.get(path, (404, ""))
                self.send_response(status)
                self.end_headers()
                self.wfile.write(body.encode())

            def log_message(self, *args):
                pass

        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return f"http://127.0.0.1:{server.server_port}", seen

    def narinfo(self, name, *refs):
        names = " ".join(store_path(r).rpartition("/")[2] for r in refs)
        body = f"StorePath: {store_path(name)}\nReferences: {names}\nSig: k:v==\n"
        return {narinfo_path(name): (200, body)}

    def test_reads_references(self):
        url, _ = self.serve(self.narinfo("tool", "lib", "tool") | self.narinfo("lib"))
        lookup = substituter_lookup([url])
        self.assertEqual(
            lookup(store_path("tool")), [store_path("lib"), store_path("tool")]
        )
        self.assertEqual(lookup(store_path("lib")), [])

    def test_references_field_is_optional(self):
        url, _ = self.serve({narinfo_path("tool"): (200, f"StorePath: {store_path('tool')}\n")})
        self.assertEqual(substituter_lookup([url])(store_path("tool")), [])

    def test_a_page_that_is_not_the_narinfo_is_an_error(self):
        url, _ = self.serve({narinfo_path("tool"): (200, "<html>maintenance</html>")})
        with self.assertRaises(ValueError):
            substituter_lookup([url])(store_path("tool"))

    def test_falls_through_to_the_next_substituter(self):
        first, _ = self.serve({})
        second, _ = self.serve(self.narinfo("tool"))
        lookup = substituter_lookup([first, second])
        self.assertEqual(lookup(store_path("tool")), [])
        self.assertIsNone(lookup(store_path("gone")))

    def test_each_lookup_run_bypasses_the_cdn(self):
        url, seen = self.serve({})
        substituter_lookup([url])(store_path("tool"))
        substituter_lookup([url])(store_path("tool"))
        queries = [query for _, query in seen]
        self.assertTrue(all(queries))
        self.assertEqual(len(set(queries)), 2)

    def test_server_error_is_not_reported_as_missing(self):
        url, seen = self.serve({narinfo_path("tool"): (503, "")})
        with self.assertRaises(OSError):
            substituter_lookup([url], retry_delay=0)(store_path("tool"))
        self.assertGreater(len(seen), 1)

    def test_truncated_response_is_retried(self):
        url, seen = self.serve(self.narinfo("tool", "lib"))
        read = http.client.HTTPResponse.read
        outcomes = [http.client.IncompleteRead(b""), None]

        def flaky(response, *args):
            if error := outcomes.pop(0):
                raise error
            return read(response, *args)

        with mock.patch.object(http.client.HTTPResponse, "read", flaky):
            references = substituter_lookup([url], retry_delay=0)(store_path("tool"))
        self.assertEqual(references, [store_path("lib")])
        self.assertEqual(len(seen), 2)


if __name__ == "__main__":
    unittest.main()
