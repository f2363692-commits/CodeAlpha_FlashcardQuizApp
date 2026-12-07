import { OpenAiCompatibleAdapter } from './groq_adapter';

export class OpenRouterAdapter extends OpenAiCompatibleAdapter {
  constructor(
    apiKey: string | undefined,
    baseUrl: string = 'https://openrouter.ai/api/v1',
  ) {
    super('openrouter', 'OpenRouter', apiKey, baseUrl, {
      'x-title': 'Flashcard Quiz App Gateway',
    });
  }
}
