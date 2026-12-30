from fastapi import APIRouter, Request
from fastapi.responses import StreamingResponse
import asyncio, json
router = APIRouter()
@router.get("/visitor/stream")
async def visitor_stream(request: Request, token: str):
    async def event_generator():
        while True:
            if await request.is_disconnected(): break
            yield f"data: {json.dumps({'type': 'heartbeat'})}\n\n"
            await asyncio.sleep(25)
    return StreamingResponse(event_generator(), media_type="text/event-stream", headers={"Cache-Control": "no-cache", "Connection": "keep-alive", "X-Accel-Buffering": "no"})
