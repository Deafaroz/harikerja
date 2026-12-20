export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === "/.well-known/assetlinks.json") {
      const asset = await env.ASSETS.fetch(new Request(new URL("/assetlinks.json", request.url), request));
      const headers = new Headers(asset.headers);
      headers.set("Content-Type", "application/json");
      return new Response(asset.body, { status: asset.status, headers });
    }
    const response = await env.ASSETS.fetch(request);
    if (response.status === 404) {
      const notFound = await env.ASSETS.fetch(new Request(new URL("/404.html", request.url), request));
      if (notFound.status === 200) {
        return new Response(notFound.body, { status: 404, headers: notFound.headers });
      }
    }
    return response;
  }
};
