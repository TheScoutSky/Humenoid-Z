"""LLM provider boundary. Provider implementations return validated bridge proposals."""
import json
import urllib.request


class GeminiProvider:
    def __init__(self, model, api_key, config, schema, instructions, parse_generation, strict_loads):
        self.model = model
        self.api_key = api_key
        self.config = config
        self.schema = schema
        self.instructions = instructions
        self.parse_generation = parse_generation
        self.strict_loads = strict_loads

    def generate(self, request):
        body = {'systemInstruction': {'parts': [{'text': self.instructions}]},
                'contents': [{'role': 'user', 'parts': [{'text': json.dumps(request, ensure_ascii=False)}]}],
                'generationConfig': {'responseMimeType': 'application/json', 'responseJsonSchema': self.schema,
                                     'maxOutputTokens': 2048, 'temperature': 0.4}}
        http = urllib.request.Request(
            f'https://generativelanguage.googleapis.com/v1beta/models/{self.model}:generateContent',
            data=json.dumps(body).encode(), headers={'Content-Type': 'application/json', 'x-goog-api-key': self.api_key})
        class NoRedirect(urllib.request.HTTPRedirectHandler):
            def redirect_request(self, *args, **kwargs):
                return None
        opener = urllib.request.build_opener(NoRedirect())
        with opener.open(http, timeout=min(20, max(1, self.config.get('timeout_seconds', 15)))) as response:
            raw = response.read(65537)
        if len(raw) > 65536:
            raise ValueError('response too large')
        return self.parse_generation(self.strict_loads(raw), request)
