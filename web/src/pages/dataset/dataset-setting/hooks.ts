import { DocumentParserType, LlmModelType } from '@/constants/knowledge';
import { useSetModalState } from '@/hooks/common-hooks';

import { useFetchKnowledgeBaseConfiguration } from '@/hooks/use-knowledge-request';
import { useSelectLlmOptionsByModelType } from '@/hooks/use-llm-request';
import { useSelectParserList } from '@/hooks/use-user-setting-request';
import kbService from '@/services/knowledge-service';
import { useIsFetching } from '@tanstack/react-query';
import { pick } from 'lodash';
import { useCallback, useEffect, useState } from 'react';
import { UseFormReturn } from 'react-hook-form';
import { useParams, useSearchParams } from 'umi';
import { z } from 'zod';
import { formSchema } from './form-schema';

// The value that does not need to be displayed in the analysis method Select
const HiddenFields = ['email', 'picture', 'audio'];

export function useSelectChunkMethodList() {
  const parserList = useSelectParserList();

  const filtered = parserList.filter(
    (x) => !HiddenFields.some((y) => y === x.value),
  );

  if (filtered.some((x) => x.value === DocumentParserType.Outlined)) {
    return filtered;
  }

  const outlinedOption = {
    value: DocumentParserType.Outlined,
    label: 'Outlined',
  };

  const insertAfterManual = filtered.findIndex(
    (x) => x.value === DocumentParserType.Manual,
  );
  if (insertAfterManual >= 0) {
    return [
      ...filtered.slice(0, insertAfterManual + 1),
      outlinedOption,
      ...filtered.slice(insertAfterManual + 1),
    ];
  }

  return [...filtered, outlinedOption];
}

export function useSelectEmbeddingModelOptions() {
  const allOptions = useSelectLlmOptionsByModelType();
  return allOptions[LlmModelType.Embedding];
}

export function useHasParsedDocument(isEdit?: boolean) {
  const { data: knowledgeDetails } = useFetchKnowledgeBaseConfiguration({
    isEdit,
  });
  return knowledgeDetails.chunk_num > 0;
}

export const useFetchKnowledgeConfigurationOnMount = (
  form: UseFormReturn<z.infer<typeof formSchema>, any, undefined>,
) => {
  const { data: knowledgeDetails } = useFetchKnowledgeBaseConfiguration();

  useEffect(() => {
    if (!knowledgeDetails) {
      return;
    }

    const defaultParserConfig =
      form.formState?.defaultValues?.parser_config ?? {};
    let parsedParserConfig: Record<string, any> = {};
    const rawParserConfig = (knowledgeDetails as { parser_config?: unknown })
      .parser_config;
    if (rawParserConfig && typeof rawParserConfig === 'object') {
      parsedParserConfig = rawParserConfig as Record<string, any>;
    } else if (typeof rawParserConfig === 'string') {
      try {
        parsedParserConfig = JSON.parse(rawParserConfig) as Record<string, any>;
      } catch {
        parsedParserConfig = {};
      }
    }
    const raptorConfig =
      parsedParserConfig.raptor && typeof parsedParserConfig.raptor === 'object'
        ? parsedParserConfig.raptor
        : {};
    const graphragConfig =
      parsedParserConfig.graphrag &&
      typeof parsedParserConfig.graphrag === 'object'
        ? parsedParserConfig.graphrag
        : {};
    const imageTableContextWindow =
      parsedParserConfig.image_table_context_window ??
      parsedParserConfig.image_context_size ??
      parsedParserConfig.table_context_size ??
      defaultParserConfig.image_table_context_window;

    const parser_config = {
      ...defaultParserConfig,
      ...parsedParserConfig,
      image_table_context_window: imageTableContextWindow,
      raptor: {
        ...defaultParserConfig?.raptor,
        ...raptorConfig,
        use_raptor: true,
      },
      graphrag: {
        ...defaultParserConfig?.graphrag,
        ...graphragConfig,
        use_graphrag: true,
      },
    };
    const formValues = {
      ...pick({ ...knowledgeDetails, parser_config: parser_config }, [
        'description',
        'name',
        'permission',
        'embd_id',
        'parser_id',
        'language',
        'parser_config',
        'connectors',
        'pagerank',
        'avatar',
      ]),
    } as z.infer<typeof formSchema>;
    form.reset(formValues);
  }, [form, knowledgeDetails]);

  return knowledgeDetails;
};

export const useSelectKnowledgeDetailsLoading = () =>
  useIsFetching({ queryKey: ['fetchKnowledgeDetail'] }) > 0;

export const useRenameKnowledgeTag = () => {
  const [tag, setTag] = useState<string>('');
  const {
    visible: tagRenameVisible,
    hideModal: hideTagRenameModal,
    showModal: showFileRenameModal,
  } = useSetModalState();

  const handleShowTagRenameModal = useCallback(
    (record: string) => {
      setTag(record);
      showFileRenameModal();
    },
    [showFileRenameModal],
  );

  return {
    initialName: tag,
    tagRenameVisible,
    hideTagRenameModal,
    showTagRenameModal: handleShowTagRenameModal,
  };
};

export const useHandleKbEmbedding = () => {
  const { id } = useParams();
  const [searchParams] = useSearchParams();
  const knowledgeBaseId = searchParams.get('id') || id;
  const handleChange = useCallback(
    async ({ embed_id }: { embed_id: string }) => {
      const res = await kbService.checkEmbedding({
        kb_id: knowledgeBaseId,
        embd_id: embed_id,
      });
      return res.data;
    },
    [knowledgeBaseId],
  );
  return {
    handleChange,
  };
};
