<?php

namespace Tests\Unit;

use App\Support\PostalAccount;
use PHPUnit\Framework\TestCase;

class PostalAccountTest extends TestCase
{
    public function test_a_rip_is_read_however_it_is_typed(): void
    {
        foreach (['00799999004147536876', '007 99999 0041475368 76', '٠٠٧٩٩٩٩٩٠٠٤١٤٧٥٣٦٨٧٦', '007-99999-0041475368-76'] as $typed) {
            $account = PostalAccount::parse($typed);
            $this->assertSame(['00799999004147536876', '0041475368', true], [$account->number, $account->ccp, $account->keyMatches]);
        }
        $this->assertSame('007 99999 0041475368 76', PostalAccount::format('00799999004147536876'));
    }

    public function test_one_wrong_or_swapped_digit_breaks_the_key(): void
    {
        $this->assertFalse(PostalAccount::parse('00799999004147538676')->keyMatches);
        $this->assertFalse(PostalAccount::parse('00799999004147536976')->keyMatches);
    }

    public function test_a_ccp_number_with_or_without_its_key(): void
    {
        foreach (['41475368', '0041475368', '0041475368 76', '41475368 clé 76', '٤١٤٧٥٣٦٨'] as $typed) {
            $this->assertSame('0041475368', PostalAccount::parse($typed)->number);
        }
        $this->assertSame('00799999004147536876', PostalAccount::ripOf('41475368'));
    }

    public function test_an_incomplete_number_is_not_an_account(): void
    {
        foreach ([null, '', '123', '0079999900414753687', '007999990041475368761', 'CCP'] as $typed) {
            $this->assertNull(PostalAccount::parse($typed));
        }
    }

    public function test_an_account_of_another_bank_is_accepted_without_a_ccp(): void
    {
        $account = PostalAccount::parse('00200012345678901234');
        $this->assertSame([null, null], [$account->ccp, $account->keyMatches]);
    }
}
