# Conformance check with the official MCP Python SDK (pip install mcp): python test_mcp_client.py http http://127.0.0.1:8770/mcp
#   or via the stdio bridge: python test_mcp_client.py stdio metroville_mcp_bridge.py http://127.0.0.1:8770/mcp
# NOTE: it builds roads and zones in the running city.
import asyncio, json, sys
from mcp import Client
from mcp.client.stdio import StdioServerParameters

def show(tag, res):
    txt = res.content[0].text if res.content else ""
    print(f"{tag}: isError={res.is_error if hasattr(res,'is_error') else res.isError} :: {txt.splitlines()[0] if txt else ''}")
    return json.loads(txt.split("\n", 1)[1]) if "\n" in txt else {}

async def main():
    target = sys.argv[2] if sys.argv[1] == "http" else StdioServerParameters(command=sys.executable, args=[sys.argv[2], "--url", sys.argv[3]])
    async with Client(target) as c:
        info = getattr(c, "initialize_result", None) or getattr(c, "server_info", None)
        print("CONNECTED", type(info).__name__, getattr(info, "protocol_version", getattr(info, "protocolVersion", "")))
        tools = await c.list_tools()
        print("TOOLS", len(tools.tools), [t.name for t in tools.tools][:6], "...")
        st = show("status", await c.call_tool("get_city_status", {}))
        cp = st["road_connection_points"][0]
        gx, gy = cp["x"] - 60, cp["y"] + 260
        show("grid", await c.call_tool("build_road_grid", {"x": gx, "y": gy, "width": 300, "height": 240, "spacing": 95}))
        show("zone", await c.call_tool("zone_area", {"x": gx, "y": gy, "radius": 140, "zone": "res_low"}))
        show("wind", await c.call_tool("place_building", {"type": "wind", "x": gx - 200, "y": gy - 150}))
        show("bad", await c.call_tool("place_building", {"type": "university", "x": gx, "y": gy}))
        try:
            r = await c.call_tool("no_such_tool", {})
            print("unknown tool ->", r)
        except Exception as e:
            print("unknown tool ->", type(e).__name__, str(e)[:70])

asyncio.run(main())
