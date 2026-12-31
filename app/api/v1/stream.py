"""SSE endpoint.

Phase 3 will add real event fan-out (Redis pub/sub or DB tail).
For now it emits ONLY heartbeats (type=heartbeat) so proxies/clients can
verify the pipe. Clients must ignore heartbeat events.
"""
import asyncio
import json

from fastapi import APIRouter, Request
from fastapi.responses import StreamingResponse

router = APIRouter()
HEARTBEAT_SECONDS = 25


@router.get("/visitor/stream")
async def visitor_stream(request: Request, token: str):
    async def event_generator():
        while not await request.is_disconnected():
            yield f"data: {json.dumps({'type': 'heartbeat'})}\n\n"
            await asyncio.sleep(HEARTBEAT_SECONDS)

    return StreamingResponse(
        event_generator(),
        media_type="text/event-stream",
        headers={
            "Cache-Control": "no-cache",
            "Connection": "keep-alive",
            "X-Accel-Buffering": "no",  # disable proxy buffering (OLS/nginx)
        },
    )
