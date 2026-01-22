import {
  AutoKeywordsFormField,
  AutoQuestionsFormField,
} from '@/components/auto-keywords-form-field';
import { ChildrenDelimiterForm } from '@/components/children-delimiter-form';
import { DelimiterFormField } from '@/components/delimiter-form-field';
import { LayoutRecognizeFormField } from '@/components/layout-recognize-form-field';
import { MaxTokenNumberFormField } from '@/components/max-token-number-from-field';
import { useEffect } from 'react';
import { useFormContext, useWatch } from 'react-hook-form';
import {
  ConfigurationFormContainer,
  MainContainer,
} from '../configuration-form-container';
import {
  AutoMetadata,
  EnableTocToggle,
  ImageContextWindow,
  OverlappedPercent,
} from './common-item';

const isMinerUValue = (value?: unknown) => {
  if (typeof value !== 'string' || !value) {
    return false;
  }
  const lowered = value.toLowerCase();
  return lowered === 'mineru' || lowered.endsWith('@mineru');
};

const mineruOptionFilter = (value: string) => {
  const lowered = value.toLowerCase();
  return lowered === 'mineru' || lowered.endsWith('@mineru');
};

const mineruOnlyOptions = [{ label: 'MinerU', value: 'MinerU' }];

export function OutlinedConfiguration() {
  const form = useFormContext();
  const layoutRecognize = useWatch({
    control: form.control,
    name: 'parser_config.layout_recognize',
  });

  useEffect(() => {
    if (!isMinerUValue(layoutRecognize)) {
      form.setValue('parser_config.layout_recognize', 'MinerU');
    }
  }, [form, layoutRecognize]);

  return (
    <MainContainer>
      <ConfigurationFormContainer>
        <LayoutRecognizeFormField
          optionFilter={mineruOptionFilter}
          optionsWithoutLLM={mineruOnlyOptions}
        />
        <MaxTokenNumberFormField initialValue={512}></MaxTokenNumberFormField>
        <DelimiterFormField></DelimiterFormField>
        <ChildrenDelimiterForm />
        <EnableTocToggle />
        <ImageContextWindow />
        <AutoMetadata />
        <OverlappedPercent />
      </ConfigurationFormContainer>
      <ConfigurationFormContainer>
        <AutoKeywordsFormField></AutoKeywordsFormField>
        <AutoQuestionsFormField></AutoQuestionsFormField>
      </ConfigurationFormContainer>
    </MainContainer>
  );
}
