module SavedLinksHelper
  SHOWN = 3

  # What the bookmark runs on the page he is reading: it opens Stockerly with the address, the
  # title and what he selected, and nothing else.
  def bookmark_code(address)
    limits = SavedLink::LONGEST
    "javascript:(()=>{const e=encodeURIComponent,s=String(window.getSelection()).slice(0,#{limits[:quote]});" \
      "window.open(#{address.to_json}+'?url='+e(location.href)+'&title='+e(document.title.slice(0,#{limits[:title]}))+'&quote='+e(s),'_blank','noopener')})()"
  end
end
