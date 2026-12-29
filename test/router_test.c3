module router_test;

import cono::router;
import cono::enums;

fn void test_static_route_found() @test
{
	Router router;
	router.init();

	router.add_route("/hello", enums::HttpVerb.GET, null);
	RouteInfo* route = router.find_route("/hello", enums::HttpVerb.GET);
	assert(route != null);
	assert(route.param_names.len == 0);
	router.free();
}

fn void test_static_route_not_found_for_other_method() @test
{
	Router router;
	router.init();
	router.add_route("/hello", enums::HttpVerb.GET, null);
	RouteInfo* route = router.find_route("/hello", enums::HttpVerb.POST);
	assert(route == null);
	router.free();
}

fn void test_route_params() @test
{
	Router router;
	router.init();
	router.add_route("/user/:id", enums::HttpVerb.GET, null);
	RouteInfo* route = router.find_route("/user/123", enums::HttpVerb.GET);
	assert(route != null);
	router.free();
}

fn void test_route_params_extract_names() @test
{
	Router router;
	router.init();
	router.add_route("/user/:id/post/:pid", enums::HttpVerb.GET, null);
	RouteInfo* route = router.find_route("/user/123/post/456", enums::HttpVerb.GET);
	assert(route != null);
	assert(route.param_names.len == 2);
	router.free();
}

fn void test_wildcard_route() @test
{
	Router router;
	router.init();
	router.add_route("/api/*", enums::HttpVerb.GET, null);
	RouteInfo* route = router.find_route("/api/users/list", enums::HttpVerb.GET);
	assert(route != null);
	router.free();
}

fn void test_wildcard_route_matches_deep() @test
{
	Router router;
	router.init();
	router.add_route("/static/*", enums::HttpVerb.GET, null);
	assert(router.find_route("/static/css/style.css", enums::HttpVerb.GET) != null);
	assert(router.find_route("/static/js/app.js", enums::HttpVerb.GET) != null);
	router.free();
}

fn void test_404_when_no_routes() @test
{
	Router router;
	router.init();
	RouteInfo* route = router.find_route("/anything", enums::HttpVerb.GET);
	assert(route == null);
	router.free();
}

fn void test_method_isolation() @test
{
	Router router;
	router.init();
	router.add_route("/x", enums::HttpVerb.GET, null);
	router.add_route("/x", enums::HttpVerb.POST, null);
	assert(router.find_route("/x", enums::HttpVerb.GET) != null);
	assert(router.find_route("/x", enums::HttpVerb.POST) != null);
	assert(router.find_route("/x", enums::HttpVerb.PUT) == null);
	router.free();
}

fn void test_duplicate_route_warning_no_crash() @test
{
	Router router;
	router.init();
	router.add_route("/dup", enums::HttpVerb.GET, null);
	router.add_route("/dup", enums::HttpVerb.GET, null); // should warn, not crash
	assert(router.find_route("/dup", enums::HttpVerb.GET) != null);
	router.free();
}
