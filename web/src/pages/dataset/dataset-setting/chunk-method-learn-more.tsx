import { Button } from '@/components/ui/button';
import {
  Sheet,
  SheetContent,
  SheetHeader,
  SheetTitle,
  SheetTrigger,
} from '@/components/ui/sheet';
import { cn } from '@/lib/utils';
import { t } from 'i18next';
import { X } from 'lucide-react';
import { useState } from 'react';
import CategoryPanel from './category-panel';

export default ({ parserId }: { parserId: string }) => {
  const [visible, setVisible] = useState(false);

  return (
    <>
      <div className={cn('flex lg:hidden')}>
        <Sheet open={visible} onOpenChange={setVisible}>
          <SheetTrigger asChild>
            <Button variant="outline">{t('knowledgeDetails.learnMore')}</Button>
          </SheetTrigger>
          <SheetContent side="bottom" className="h-[80vh] p-0">
            <SheetHeader className="p-5 pb-0">
              <SheetTitle>{t('knowledgeDetails.learnMore')}</SheetTitle>
            </SheetHeader>
            <div className="h-[calc(80vh-72px)] overflow-auto p-5 pt-3">
              <CategoryPanel chunkMethod={parserId}></CategoryPanel>
            </div>
          </SheetContent>
        </Sheet>
      </div>

      <div className={cn('hidden flex-1 flex-col lg:flex')}>
        <div>
          <Button
            variant="outline"
            onClick={() => {
              setVisible(!visible);
            }}
          >
            {t('knowledgeDetails.learnMore')}
          </Button>
        </div>
        <div
          className="bg-[#FFF]/10 p-[20px] rounded-[12px] mt-[10px] relative flex-1 overflow-auto"
          style={{ display: visible ? 'block' : 'none' }}
        >
          <CategoryPanel chunkMethod={parserId}></CategoryPanel>
          <div
            className="absolute right-1 top-1 cursor-pointer hover:text-[#FFF]/30"
            onClick={() => {
              setVisible(false);
            }}
          >
            <X />
          </div>
        </div>
      </div>
    </>
  );
};
