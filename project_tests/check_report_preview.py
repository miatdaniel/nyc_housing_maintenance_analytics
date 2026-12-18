"""Render an exported report page and verify its displayed business measures."""

import argparse
import re
from pathlib import Path

import pypdfium2 as pdfium


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pdf", type=Path)
    parser.add_argument("image", type=Path)
    parser.add_argument("--expected", action="append", default=[])
    parser.add_argument("--expected-card", action="append", default=[])
    parser.add_argument("--private", action="store_true", help="Do not print report text or expected private values.")
    arguments = parser.parse_args()
    document = pdfium.PdfDocument(arguments.pdf)
    if len(document) != 1:
        raise ValueError("The preview check expects one exported report page.")
    page = document[0]
    text_page = page.get_textpage()
    text = text_page.get_text_range()
    page.render(scale=1.0).to_pil().save(arguments.image)
    for value in arguments.expected:
        if value not in text:
            if arguments.private:
                raise AssertionError("The private report does not display an expected value.")
            raise AssertionError(f"The rendered page does not display the expected value: {value}")
    normalized_text = re.sub(r"\s+", " ", text)
    for specification in arguments.expected_card:
        title, value = specification.split("=", 1)
        if not re.search(re.escape(title) + r"\s+" + re.escape(value) + r"(?=\s|$)", normalized_text):
            if arguments.private:
                raise AssertionError("A private report card does not display its exact expected value.")
            raise AssertionError(f"The card does not display its exact expected value: {title} = {value}")
    print("Rendered page count: 1")
    print("Expected displayed values: passed")
    if not arguments.private:
        print(text[:4000].encode("ascii", "backslashreplace").decode("ascii"))
    text_page.close()
    page.close()
    document.close()


if __name__ == "__main__":
    main()
