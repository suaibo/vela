"""Replay the same predicted facts through Graphiti's native add_episode path."""

import asyncio
import json
import os
from pathlib import Path
from time import perf_counter
from uuid import uuid4

from compare import (Encoder, FalkorDriver, Graphiti, LLMConfig, OpenAIGenericClient,
                     Op, DateFilter, SearchFilters, EDGE_HYBRID_SEARCH_RRF, read_answer, stamp)
from extract import load, save
from graphiti_core.nodes import EpisodeType
import httpx
from openai import AsyncOpenAI


async def run():
    group = "native_" + uuid4().hex
    calls = []

    async def count_request(request):
        calls.append(request.url.path)

    base = "http://127.0.0.1:56440/v1"
    os.environ.update(OPENAI_BASE_URL=base, OPENAI_API_KEY="local")
    config = LLMConfig(api_key="local", model="local", small_model="local", base_url=base, temperature=0)
    async with httpx.AsyncClient(trust_env=False, timeout=180,
                                 event_hooks={"request": [count_request]}) as http:
        llm = OpenAIGenericClient(config, max_tokens=768,
                                  client=AsyncOpenAI(api_key="local", base_url=base, http_client=http))
        encoder = Encoder(Path(".bench-env"))
        driver = FalkorDriver(host="127.0.0.1", port=56439, database=group)
        graph = Graphiti(graph_driver=driver, llm_client=llm, embedder=encoder,
                         store_raw_episode_content=False, max_coroutines=1)
        rows, questions = load("predicted.json"), load("questions.json")
        episodes, outcomes = [], []
        search = EDGE_HYBRID_SEARCH_RRF.model_copy(deep=True)
        search.limit = 3
        try:
            await graph.build_indices_and_constraints()
            for sid, day, _ in load("sessions.json"):
                facts = [{"subject": subject, "relation": field, "value": value}
                         for session, subject, field, value in rows if session == sid]
                if facts:
                    start, before = perf_counter(), len(calls)
                    result = await graph.add_episode(name=sid, episode_body=json.dumps(facts),
                                                     source=EpisodeType.json, source_description="Vela memory updates",
                                                     reference_time=stamp(day), group_id=group)
                    episodes.append({"session": sid, "calls": len(calls) - before,
                                     "seconds": round(perf_counter() - start, 2),
                                     "edges": [e.fact for e in result.edges]})
                    print(sid, "indexed", len(result.edges), "edges", flush=True)
                for qid, cutoff, text, expected, _ in questions:
                    if day != cutoff:
                        continue
                    at = stamp(day).replace(hour=23)
                    filters = SearchFilters(valid_at=[[DateFilter(comparison_operator=Op.is_null)],
                                                      [DateFilter(comparison_operator=Op.less_than_equal, date=at)]],
                                            invalid_at=[[DateFilter(comparison_operator=Op.is_null)],
                                                        [DateFilter(comparison_operator=Op.greater_than, date=at)]])
                    vector = encoder.encode("query: " + text)
                    start = perf_counter()
                    found = await graph.search_(text, config=search, group_ids=[group], driver=driver,
                                                search_filter=filters, query_vector=vector)
                    elapsed = (perf_counter() - start) * 1000
                    evidence = [e.fact for e in found.edges]
                    answer = read_answer(text, evidence)
                    outcomes.append({"question": qid, "evidence": evidence, "answer": answer,
                                     "correct": answer.strip().casefold() == expected.casefold(),
                                     "retrieval_ms": round(elapsed, 2)})
                save("results-native.json", {"episodes": episodes, "queries": outcomes,
                                             "ingestion_calls": len(calls)})
        finally:
            await graph.close()


if __name__ == "__main__":
    asyncio.run(run())
