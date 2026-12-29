module cono::router;

import std::collections::list;
import std::collections::map;
import std::io;
import std::core::mem;

import cono::types;
import cono::enums;
import cono::http;

faultdef
	ROUTE_NOT_FOUND, METHOD_NOT_ALLOWED, INVALID_PATH, DUPLICATE_ROUTE
;

enum NodeType
{
	STATIC,
	PARAM,
	WILDCARD
}

struct RouteInfo
{
	String path;
	enums::HttpVerb method;
	types::HandlerFn handler_fn;
	String[] param_names;
}

struct TrieNode
{
	String segment;
	map::HashMap{String, TrieNode} children;
	TrieNode* param_child;
	TrieNode* wildcard_child;
	RouteInfo* route;
	String param_name;
}

fn void TrieNode.free(TrieNode* self)
{
	foreach (key : self.children.keys(tmem))
	{
		self.children[key]!!.free();
	}
	self.children.free();

	if (self.param_child)
	{
		self.param_child.free();
		mem::free(self.param_child);
		self.param_child = null;
	}
	if (self.wildcard_child)
	{
		self.wildcard_child.free();
		mem::free(self.wildcard_child);
		self.wildcard_child = null;
	}
	// Free the route registered at this node (stable_route) and its param
	// name array. The same param_names array is referenced by _routes_storage,
	// which only frees its backing array, not the RouteInfo contents.
	if (self.route)
	{
		if (self.route.param_names.ptr != null) { free(self.route.param_names.ptr); }
		free(self.route);
		self.route = null;
	}
}

struct Router
{
	map::HashMap{String, TrieNode} method_tries;
	list::List{RouteInfo} _routes_storage;
}

fn Router* Router.init(&self)
{
	self.method_tries.init(mem);
	self._routes_storage.init(mem);
	return self;
}

fn void Router.free(&self)
{
	foreach (key : self.method_tries.keys(tmem))
	{
		self.method_tries[key]!!.free();
	}
	self.method_tries.free();
	self._routes_storage.free();
}

fn TrieNode* Router.get_or_create_root(&self, enums::HttpVerb method)
{
	String method_key = method.str_val;
	if (!self.method_tries.has_key(method_key))
	{
		TrieNode root;
		root.segment = "/";
		root.children.init(mem);
		root.param_child = null;
		root.wildcard_child = null;
		root.route = null;
		root.param_name = "";

		self.method_tries.set(method_key, root);
	}
	return &self.method_tries[method_key];
}

fn void Router.add_route(&self, String path, enums::HttpVerb method, types::HandlerFn handler)
{
	if (path.len == 0 || path[0] != '/')
	{
		io::printfn("[ERROR] Invalid path format: `%s`", path);
		return;
	}

	TrieNode* current = self.get_or_create_root(method);

	String[] parts = path.tsplit("/");
	list::List{String} param_names;
	param_names.init(mem);
	defer param_names.free();

	foreach (part : parts)
	{
		if (part.len == 0)
		{
			continue;
		}

		if (part.starts_with(":"))
		{
			String p_name = part[1..];
			if (p_name.len == 0)
			{
				io::printfn("[ERROR] Empty parameter name in path: %s", path);
				return;
			}
			param_names.push(p_name);

			if (!current.param_child)
			{
				TrieNode* node = mem::new(TrieNode);
				node.segment = part;
				node.children.init(mem);
				node.param_name = p_name;
				current.param_child = node;
			}
			else if (current.param_child.param_name != p_name)
			{
				io::printfn("[WARNING] Parameter name mismatch at same level: %s vs %s",
					current.param_child.param_name, p_name);
			}
			current = current.param_child;
		}
		else if (part == "*")
		{
			if (!current.wildcard_child)
			{
				TrieNode* node = mem::new(TrieNode);
				node.segment = "*";
				node.children.init(mem);
				current.wildcard_child = node;
			}
			current = current.wildcard_child;
			break;
		}
		else
		{
			if (!current.children.has_key(part))
			{
				TrieNode node;
				node.segment = part;
				node.children.init(mem);
				current.children.set(part, node);
			}
			current = &current.children[part];
		}
	}

	if (current.route)
	{
		io::printfn("[WARNING] Duplicate route path: %s %s", method.str_val, path);
		return;
	}

	String[] p_names = param_names.to_array(mem);
	RouteInfo route = { .path = path, .method = method, .handler_fn = handler, .param_names = p_names };
	self._routes_storage.push(route);

	RouteInfo* stable_route = mem::new(RouteInfo);
	*stable_route = route;
	current.route = stable_route;
}

fn RouteInfo* Router.search_trie(&self, TrieNode* node, String[] parts, int index, list::List{String}* param_values)
{
	if (index >= parts.len)
	{
		if (node.route)
		{
			return node.route;
		}
		if (node.wildcard_child && node.wildcard_child.route)
		{
			return node.wildcard_child.route;
		}
		return null;
	}

	String part = parts[index];
	if (part.len == 0)
	{
		return self.search_trie(node, parts, index + 1, param_values);
	}

	if (node.children.has_key(part))
	{
		RouteInfo* res = self.search_trie(&node.children[part], parts, index + 1, param_values);
		if (res)
		{
			return res;
		}
	}

	if (node.param_child)
	{
		param_values.push(part);
		RouteInfo* res = self.search_trie(node.param_child, parts, index + 1, param_values);
		if (res)
		{
			return res;
		}
		(void)param_values.pop();
	}

	if (node.wildcard_child && node.wildcard_child.route)
	{
		return node.wildcard_child.route;
	}

	return null;
}

fn RouteInfo* Router.find_route(&self, String pathname, enums::HttpVerb method)
{
	if (!self.method_tries.has_key(method.str_val))
	{
		return null;
	}

	TrieNode* root = &self.method_tries[method.str_val];
	String[] parts = pathname.tsplit("/");

	list::List{String} param_vals;
	param_vals.init(tmem);

	return self.search_trie(root, parts, 0, &param_vals);
}

fn types::Response Router.handle_request(&self, types::Request* request, types::Context ctx)
{
	if (!self.method_tries.has_key(request.method.str_val))
	{
		DString body;
		body.tinit();
		body.append("{\"error\": \"Route not found\"}");
		return (types::Response){
			.status = 404,
			.status_text = enums::StatusText.NOT_FOUND,
			.data = body,
			.content_type = enums::ContentType.JSON
		};
	}

	TrieNode* root = &self.method_tries[request.method.str_val];
	String[] parts = request.pathname.tsplit("/");

	list::List{String} param_vals;
	param_vals.init(mem);
	defer param_vals.free();

	RouteInfo* route = self.search_trie(root, parts, 0, &param_vals);

	if (route)
	{
		if (route.param_names.len > 0 && param_vals.len() > 0)
		{
			for (usz i = 0; i < route.param_names.len && i < (usz)param_vals.len(); i++)
			{
				request.params.set(route.param_names[i], param_vals[(long)i]);
			}
		}
		return route.handler_fn(ctx);
	}
	else
	{
		DString body;
		body.tinit();
		body.append("{\"error\": \"Route not found\"}");
		return (types::Response){
			.status = 404,
			.status_text = enums::StatusText.NOT_FOUND,
			.data = body,
			.content_type = enums::ContentType.JSON
		};
	}
}
