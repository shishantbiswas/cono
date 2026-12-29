module router_edge_test;

import cono::router;
import cono::enums;

// ---------------------------------------------------------------------------
// Param extraction verification
// ---------------------------------------------------------------------------

fn void test_param_names_stored() @test
{
	Router router;
	router.init();

	router.add_route("/user/:id", enums::HttpVerb.GET, null);
	RouteInfo* route = router.find_route("/user/42", enums::HttpVerb.GET);
	assert(route != null);
	assert(route.param_names.len == 1);
	router.free();
}

fn void test_multiple_params_in_order() @test
{
	Router router;
	router.init();

	router.add_route("/org/:org/repo/:repo", enums::HttpVerb.GET, null);
	RouteInfo* route = router.find_route("/org/cone/repo/core", enums::HttpVerb.GET);
	assert(route != null);
	assert(route.param_names.len == 2);
	assert(route.param_names[0] == "org");
	assert(route.param_names[1] == "repo");
	router.free();
}

// ---------------------------------------------------------------------------
// Wildcard edge cases
// ---------------------------------------------------------------------------

fn void test_wildcard_at_root() @test
{
	Router router;
	router.init();

	router.add_route("/*", enums::HttpVerb.GET, null);
	RouteInfo* route = router.find_route("/anything", enums::HttpVerb.GET);
	assert(route != null);
	router.free();
}

fn void test_wildcard_matches_nested() @test
{
	Router router;
	router.init();

	router.add_route("/files/*", enums::HttpVerb.GET, null);
	assert(router.find_route("/files/a/b/c/d", enums::HttpVerb.GET) != null);
	assert(router.find_route("/files/single", enums::HttpVerb.GET) != null);
	router.free();
}

// ---------------------------------------------------------------------------
// Static vs param priority
// ---------------------------------------------------------------------------

fn void test_static_route_takes_priority_over_param() @test
{
	Router router;
	router.init();

	router.add_route("/users/me", enums::HttpVerb.GET, null);
	router.add_route("/users/:id", enums::HttpVerb.GET, null);

	RouteInfo* route = router.find_route("/users/me", enums::HttpVerb.GET);
	assert(route != null);
	assert(route.path == "/users/me");
	router.free();
}

// ---------------------------------------------------------------------------
// Param vs wildcard
// ---------------------------------------------------------------------------

fn void test_param_and_wildcard_coexist() @test
{
	Router router;
	router.init();

	router.add_route("/api/:resource", enums::HttpVerb.GET, null);
	router.add_route("/api/*", enums::HttpVerb.GET, null);

	assert(router.find_route("/api/users", enums::HttpVerb.GET) != null);
	assert(router.find_route("/api/users/list", enums::HttpVerb.GET) != null);
	router.free();
}

// ---------------------------------------------------------------------------
// Route path stored correctly
// ---------------------------------------------------------------------------

fn void test_route_path_stored() @test
{
	Router router;
	router.init();

	router.add_route("/hello/world", enums::HttpVerb.GET, null);
	RouteInfo* route = router.find_route("/hello/world", enums::HttpVerb.GET);
	assert(route != null);
	assert(route.path == "/hello/world");
	router.free();
}

// ---------------------------------------------------------------------------
// All methods on same path
// ---------------------------------------------------------------------------

fn void test_all_methods_same_path() @test
{
	Router router;
	router.init();

	router.add_route("/resource", enums::HttpVerb.GET, null);
	router.add_route("/resource", enums::HttpVerb.POST, null);
	router.add_route("/resource", enums::HttpVerb.PUT, null);
	router.add_route("/resource", enums::HttpVerb.DELETE, null);
	router.add_route("/resource", enums::HttpVerb.PATCH, null);
	router.add_route("/resource", enums::HttpVerb.HEAD, null);
	router.add_route("/resource", enums::HttpVerb.OPTIONS, null);

	assert(router.find_route("/resource", enums::HttpVerb.GET) != null);
	assert(router.find_route("/resource", enums::HttpVerb.POST) != null);
	assert(router.find_route("/resource", enums::HttpVerb.PUT) != null);
	assert(router.find_route("/resource", enums::HttpVerb.DELETE) != null);
	assert(router.find_route("/resource", enums::HttpVerb.PATCH) != null);
	assert(router.find_route("/resource", enums::HttpVerb.HEAD) != null);
	assert(router.find_route("/resource", enums::HttpVerb.OPTIONS) != null);
	assert(router.find_route("/resource", enums::HttpVerb.CONNECT) == null);
	assert(router.find_route("/resource", enums::HttpVerb.TRACE) == null);
	router.free();
}

// ---------------------------------------------------------------------------
// Root path
// ---------------------------------------------------------------------------

fn void test_root_path() @test
{
	Router router;
	router.init();

	router.add_route("/", enums::HttpVerb.GET, null);
	RouteInfo* route = router.find_route("/", enums::HttpVerb.GET);
	assert(route != null);
	router.free();
}

// ---------------------------------------------------------------------------
// Deeply nested static routes
// ---------------------------------------------------------------------------

fn void test_deeply_nested_static() @test
{
	Router router;
	router.init();

	router.add_route("/a/b/c/d/e", enums::HttpVerb.GET, null);
	assert(router.find_route("/a/b/c/d/e", enums::HttpVerb.GET) != null);
	assert(router.find_route("/a/b/c/d", enums::HttpVerb.GET) == null);
	router.free();
}
