/// Splits invoice line items across PDF pages.
public enum Pagination {
    /// Returns the index ranges of `count` rows for each page. The first page
    /// fits `firstPage` rows (it also holds the header), later pages `otherPages`.
    /// The last page must keep `footerRows` rows' worth of room for the total and
    /// payment note; if it can't, the footer gets a page of its own. Always at
    /// least one page.
    public static func pages(count: Int, firstPage: Int, otherPages: Int, footerRows: Int) -> [Range<Int>] {
        precondition(firstPage > 0 && otherPages > 0 && footerRows >= 0)
        var pages: [Range<Int>] = []
        var start = 0
        var capacity = firstPage
        while start < count {
            let end = min(start + capacity, count)
            pages.append(start..<end)
            start = end
            capacity = otherPages
        }
        if pages.isEmpty { return [0..<0] }
        let lastCapacity = pages.count == 1 ? firstPage : otherPages
        if pages[pages.count - 1].count + footerRows > lastCapacity {
            pages.append(count..<count)
        }
        return pages
    }
}
